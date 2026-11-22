local readme = require("install_snippets.readme")
local snippets = require("install_snippets")
local spec = require("install_snippets.spec")

local DOC = "# x\n\nbefore\n<!-- install:start -->\nold stuff\n<!-- install:end -->\nafter\n"

local function cli(args, cwd)
  local cmd = { os.getenv("NVIM_BIN") or "nvim", "--clean", "-l", "lua/install_snippets/cli.lua" }
  vim.list_extend(cmd, args)
  return vim.system(cmd, { cwd = cwd, stdin = false, text = true }):wait()
end

return function(t)
  t.test("readme: inject replaces only the text between markers", function()
    local out = readme.inject(DOC, "NEW\n")
    t.eq("# x\n\nbefore\n<!-- install:start -->\nNEW\n<!-- install:end -->\nafter\n", out)
    t.eq(out, readme.inject(out, "NEW\n"))
  end)

  t.test("readme: missing, duplicate or reversed markers are errors", function()
    t.raises(function()
      readme.inject("no markers", "x")
    end, "missing marker <!-- install:start -->")
    t.raises(function()
      readme.inject(DOC .. "<!-- install:end -->\n", "x")
    end, "appears more than once")
    t.raises(function()
      readme.inject("<!-- install:end -->\n<!-- install:start -->\n", "x")
    end, "must come before")
  end)

  local function build(raw, lock)
    return readme.build(spec.from_table(raw), snippets.render, lock, snippets.targets)
  end

  t.test("readme accordion: default target inline, others collapsed, compat line", function()
    local s, files = build({
      repo = "a/b.nvim",
      targets = { "vim-plug", "lazy" },
      lazy = { ft = "lua" },
      variants = { minimal = {}, full = { label = "Every option", opts = { x = 1 } } },
    }, { lazy = { version = "v1" }, ["vim-plug"] = { version = "0.1" } })
    t.eq({}, files)
    t.ok(s:find('<a id="install-snippets"></a>', 1, true), s)
    -- First listed target is the default and is not collapsed.
    t.ok(s:find("With [vim-plug](https://github.com/junegunn/vim-plug). Loads on <code>ft</code>.", 1, true), s)
    local _, n = s:gsub("<summary><b>", "")
    t.eq(1, n)
    t.ok(s:find("<summary><b>lazy.nvim</b> &nbsp;<sub>Lazy-loads on <code>ft</code>.</sub></summary>", 1, true), s)
    t.ok(s:find("<summary>Every option</summary>", 1, true), s)
    t.ok(s:find("<sub>Verified against vim-plug 0.1, lazy.nvim v1.</sub>", 1, true), s)
    t.ok(not build({ repo = "a/b.nvim", variants = { m = {} } }):find("Verified", 1, true))
  end)

  t.test("readme: readme.default picks the target up top", function()
    local s = build({ repo = "a/b.nvim", readme = { default = "mini.deps" }, variants = { m = {} } })
    t.ok(s:find("With [mini.deps]", 1, true), s)
    t.ok(s:find("<summary><b>lazy.nvim</b>", 1, true), s)
    t.raises(function()
      build({ repo = "a/b.nvim", targets = { "lazy" }, readme = { default = "vim-plug" }, variants = { m = {} } })
    end, 'readme.default: "vim-plug" is not one of this spec\'s targets')
  end)

  t.test("readme tabs: tab row, pages and images for the other targets", function()
    local s, files = build({
      repo = "a/b.nvim",
      targets = { "lazy", "vim-plug" },
      readme = { layout = "tabs", dir = "doc/install" },
      variants = { m = {} },
    })
    t.ok(s:find('<a href="#install-snippets"><picture>', 1, true), s)
    t.ok(s:find('<a href="doc/install/vim-plug.md"><picture>', 1, true), s)
    t.ok(s:find('srcset="doc/install/tabs/lazy-nvim-active-dark.svg"', 1, true), s)
    t.ok(s:find("</picture></a><a href", 1, true), "tabs are adjacent with no whitespace")
    local paths = {}
    for _, f in ipairs(files) do
      paths[f.path] = f.content
    end
    t.eq(9, #files) -- 2 targets x 2 states x 2 themes + 1 page
    local page = paths["doc/install/vim-plug.md"]
    t.ok(page, "vim-plug page")
    t.ok(page:find('<a href="../../README.md#install-snippets"><picture>', 1, true), page)
    t.ok(page:find('src="tabs/vim-plug-active-light.svg"', 1, true), page)
    t.ok(page:find("call plug#begin()", 1, true), page)
    t.ok(paths["doc/install/tabs/lazy-nvim-idle-dark.svg"]:find("<svg", 1, true))
  end)

  t.test("spec: readme settings are validated", function()
    t.raises(function()
      spec.from_table({ repo = "a/b", readme = { layout = "grid", dir = "../x", nope = 1 }, variants = { m = {} } })
    end, 'readme.layout: expected "accordion" or "tabs"', "readme.dir: expected a relative path", 'readme: unknown field "nope"')
    t.raises(function()
      spec.from_table({ repo = "a/b", variants = { m = { readme = {} } } })
    end, 'variants.m: unknown field "readme"')
  end)

  t.test("cli: generate then check on a temp copy of the fixture", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(vim.split(DOC, "\n"), dir .. "/README.md")
    local args = { "--spec", t.root .. "/fixture/install.spec.lua", "--readme", dir .. "/README.md" }
    local function run(cmd)
      return cli(vim.list_extend({ cmd }, args), t.root)
    end
    t.eq(1, run("check").code)
    local gen = run("generate")
    t.eq(0, gen.code, gen.stderr)
    t.eq(0, run("check").code)
    t.ok(run("generate").stdout:find("up to date", 1, true))
    vim.fn.delete(dir, "rf")
  end)

  t.test("cli: tabs layout writes pages and check catches a missing one", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(vim.split(DOC, "\n"), dir .. "/README.md")
    vim.fn.writefile({
      'return { repo = "a/b.nvim", targets = { "lazy", "vim-plug" }, readme = { layout = "tabs" }, variants = { m = {} } }',
    }, dir .. "/install.spec.lua")
    local args = { "--spec", dir .. "/install.spec.lua", "--readme", dir .. "/README.md" }
    local function run(cmd)
      return cli(vim.list_extend({ cmd }, args), t.root)
    end
    t.eq(0, run("generate").code)
    t.eq(1, vim.fn.filereadable(dir .. "/docs/install/vim-plug.md"))
    t.eq(1, vim.fn.filereadable(dir .. "/docs/install/tabs/vim-plug-active-dark.svg"))
    t.eq(0, run("check").code)
    vim.fn.delete(dir .. "/docs/install/vim-plug.md")
    local r = run("check")
    t.eq(1, r.code)
    t.ok(r.stderr:find("docs/install/vim-plug.md (missing)", 1, true), r.stderr)
    vim.fn.delete(dir, "rf")
  end)
end

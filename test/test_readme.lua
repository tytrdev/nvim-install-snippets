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

  t.test("readme: one details block per target, variants inside, compat line", function()
    local r = spec.from_table({
      repo = "a/b.nvim",
      targets = { "vim-plug", "lazy" },
      variants = { minimal = {}, full = { opts = { x = 1 } } },
    })
    local lock = { lazy = { version = "v1" }, ["vim-plug"] = { version = "0.1" } }
    local s = readme.section(r, snippets.render, lock)
    local _, n = s:gsub("<details>", "")
    t.eq(2, n)
    t.ok(s:find("<summary><strong>vim-plug</strong></summary>", 1, true) < s:find("lazy.nvim</strong>", 1, true))
    t.ok(s:find("#### full\n\n```vim\n", 1, true), s)
    t.ok(s:find("Verified against vim-plug 0.1, lazy.nvim v1.", 1, true), s)
    t.ok(not readme.section(r, snippets.render, nil):find("Verified", 1, true))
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
end

local mapping = require("install_snippets.mapping")
local snippets = require("install_snippets")
local spec = require("install_snippets.spec")

local function fake_target(fields)
  return {
    name = "fake",
    comment = "--",
    fields = fields,
    new = function()
      return { parts = {} }
    end,
    finish = function(out)
      return table.concat(out.comments, "\n") .. "|" .. table.concat(out.parts, ",")
    end,
  }
end

local function all_fields(entry)
  local fields = {}
  for _, f in ipairs(mapping.FIELDS) do
    fields[f] = entry
  end
  return fields
end

return function(t)
  t.test("completeness: every built-in target maps every field", function()
    for _, name in ipairs(spec.TARGETS) do
      t.eq({}, mapping.check(snippets.target(name)), name)
    end
  end)

  t.test("completeness: a missing field fails loudly", function()
    local fields = all_fields(function() end)
    fields["lazy.keys"] = nil
    t.raises(function()
      mapping.render(fake_target(fields), { repo = "a/b", main = "b", opts = {} })
    end, 'target "fake": mapping table has no entry for field "lazy.keys"')
  end)

  t.test("completeness: unknown and malformed entries are rejected", function()
    local fields = all_fields(function() end)
    fields.typo = function() end
    fields.build = "make"
    local errs = mapping.check(fake_target(fields))
    t.eq(2, #errs)
    t.ok(table.concat(errs, "\n"):find('unknown field "typo"', 1, true))
    t.ok(table.concat(errs, "\n"):find('entry for "build" must be', 1, true))
  end)

  t.test("unsupported: writes comment once and runs the fallback", function()
    local fields = all_fields(function() end)
    local nolazy = mapping.unsupported("no lazy here", function(v, _, out)
      out.parts[#out.parts + 1] = "fallback:" .. tostring(v)
    end)
    fields["lazy.event"] = nolazy
    fields["lazy.cmd"] = nolazy
    local out = mapping.render(fake_target(fields), {
      repo = "a/b",
      main = "b",
      opts = {},
      lazy = { event = "E", cmd = "C" },
    })
    t.eq("-- no lazy here|fallback:E,fallback:C", out)
  end)

  t.test("unsupported: no comment when the field is unset", function()
    local fields = all_fields(function() end)
    fields["lazy.event"] = mapping.unsupported("no lazy here")
    t.eq("|", mapping.render(fake_target(fields), { repo = "a/b", main = "b", opts = {} }))
  end)

  t.test("todo: using an unimplemented field raises", function()
    local fields = all_fields(function() end)
    fields["lazy.event"] = mapping.todo("later")
    t.raises(function()
      mapping.render(fake_target(fields), { repo = "a/b", main = "b", opts = {}, lazy = { event = "E" } })
    end, 'target "fake": field "lazy.event" is not implemented yet')
  end)

  t.test("version: ranges vs tags", function()
    local v = require("install_snippets.version")
    for _, s in ipairs({ "^1.2", "~1.2.3", ">=1.0", "*", "1", "v1.2", "1.x", "1.2.x", "1.0 - 2.0" }) do
      t.ok(v.is_range(s), s .. " should be a range")
    end
    for _, s in ipairs({ "v1.2.3", "1.2.3", "stable", "nightly", "v2.0.0-rc1" }) do
      t.ok(not v.is_range(s), s .. " should be a tag")
    end
  end)

  t.test("version: each target maps a range", function()
    local m = spec.from_table({ repo = "a/b.nvim", version = "^1.2", variants = { m = {} } }).variants.m
    t.ok(snippets.render("lazy", m):find('version = "^1.2"', 1, true))
    t.ok(snippets.render("vim.pack", m):find('version = vim.version.range("^1.2")', 1, true))
    local plug = snippets.render("vim-plug", m)
    t.ok(plug:find('" version range ^1.2 not supported by vim-plug; tracks default branch', 1, true), plug)
    t.ok(not plug:find("tag", 1, true), plug)
    local deps = snippets.render("mini.deps", m)
    t.ok(deps:find("-- version range ^1.2 not supported by mini.deps; tracks default branch", 1, true), deps)
    t.ok(not deps:find("checkout", 1, true), deps)
  end)

  t.test("version: each target maps a tag", function()
    local m = spec.from_table({ repo = "a/b.nvim", version = "v1.2.3", variants = { m = {} } }).variants.m
    t.ok(snippets.render("lazy", m):find('tag = "v1.2.3"', 1, true))
    t.ok(snippets.render("vim.pack", m):find('version = "v1.2.3"', 1, true))
    t.ok(snippets.render("vim-plug", m):find("'tag': 'v1.2.3'", 1, true))
    t.ok(snippets.render("mini.deps", m):find('checkout = "v1.2.3"', 1, true))
  end)

  t.test("lazy: vim-plug defers setup to its User autocmd only with on/for", function()
    local lazy = spec.from_table({ repo = "a/b.nvim", lazy = { cmd = "B" }, variants = { m = { opts = { x = 1 } } } })
    local out = snippets.render("vim-plug", lazy.variants.m)
    t.ok(out:find('pattern = "b.nvim", once = true, callback = setup', 1, true), out)
    t.ok(out:find('local function setup()\n  require("b").setup({', 1, true), out)
    t.ok(out:find('if pcall(require, "b") then\n  setup()\nelse', 1, true), out)
    local eager = spec.from_table({ repo = "a/b.nvim", variants = { m = {} } })
    t.ok(not snippets.render("vim-plug", eager.variants.m):find("autocmd", 1, true))
  end)

  t.test("lazy: mini.deps wraps add and setup in later() with one comment", function()
    local r = spec.from_table({ repo = "a/b.nvim", lazy = { event = "E", ft = "lua" }, variants = { m = {} } })
    local out = snippets.render("mini.deps", r.variants.m)
    local _, n = out:gsub("deferred with MiniDeps.later", "")
    t.eq(1, n)
    t.ok(out:find('MiniDeps.later(function()\n  MiniDeps.add({\n    source = "a/b.nvim",', 1, true), out)
    t.ok(out:find('  require("b").setup({})\nend)', 1, true), out)
  end)

  t.test("build: mini.deps runs the build on install and checkout", function()
    local r = spec.from_table({ repo = "a/b.nvim", build = "make", variants = { m = {} } })
    local out = snippets.render("mini.deps", r.variants.m)
    t.ok(out:find("hooks = { post_install = build, post_checkout = build }", 1, true), out)
    t.ok(out:find('vim.system({ "sh", "-c", "make" }', 1, true), out)
  end)

  t.test("version: setting both version and branch is an error", function()
    t.raises(function()
      spec.from_table({ repo = "a/b.nvim", version = "^1", variants = { m = { branch = "dev" } } })
    end, "variants.m: set version or branch, not both")
  end)

  t.test("lazy: golden output for the fixture", function()
    local r = spec.load(t.root .. "/fixture/install.spec.lua")
    for _, name in ipairs(r.names) do
      t.golden(("%s/test/golden/lazy.%s.lua"):format(t.root, name), snippets.render("lazy", r.variants[name]))
    end
  end)

  t.test("lazy: golden output is valid Lua", function()
    local r = spec.load(t.root .. "/fixture/install.spec.lua")
    for _, name in ipairs(r.names) do
      local src = snippets.render("lazy", r.variants[name])
      local chunk, err = loadstring("return " .. src)
      t.ok(chunk, err)
      local tbl = chunk()
      t.eq("example/fixture.nvim", tbl[1])
      t.eq(r.variants[name].opts, tbl.opts)
    end
  end)

  t.test("lazy: version passes through, explicit main is emitted", function()
    local r = spec.from_table({ repo = "a/b.nvim", version = "^1.2", main = "bee", variants = { m = {} } })
    t.eq('{\n  "a/b.nvim",\n  version = "^1.2",\n  main = "bee",\n  opts = {},\n}\n', snippets.render("lazy", r.variants.m))
  end)
end

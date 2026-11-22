local spec = require("install_snippets.spec")

local function base(over)
  local s = { repo = "owner/plugin.nvim", variants = { minimal = { opts = {} } } }
  for k, v in pairs(over or {}) do
    s[k] = v
  end
  return s
end

return function(t)
  t.test("validate: a minimal spec is valid", function()
    t.eq({}, spec.validate(base()))
  end)

  t.test("validate: repo is required", function()
    local s = base()
    s.repo = nil
    t.raises(function()
      spec.from_table(s)
    end, "repo: required")
  end)

  t.test("validate: repo must be owner/name", function()
    for _, bad in ipairs({ "plugin.nvim", "a/b/c", "owner/", 42 }) do
      t.raises(function()
        spec.from_table(base({ repo = bad }))
      end, 'repo: expected "owner/name"')
    end
  end)

  t.test("validate: at least one variant", function()
    t.raises(function()
      spec.from_table(base({ variants = {} }))
    end, "variants: at least one variant is required")
    local s = base()
    s.variants = nil
    t.raises(function()
      spec.from_table(s)
    end, "variants: at least one variant is required")
  end)

  t.test("validate: unknown top-level field", function()
    t.raises(function()
      spec.from_table(base({ dependancies = {} }))
    end, 'spec: unknown field "dependancies"', "allowed:")
  end)

  t.test("validate: unknown variant field", function()
    t.raises(function()
      spec.from_table(base({ variants = { full = { opts = {}, optz = {} } } }))
    end, 'variants.full: unknown field "optz"')
  end)

  t.test("validate: unknown lazy field, top level and in a variant", function()
    t.raises(function()
      spec.from_table(base({ lazy = { evnt = "VeryLazy" } }))
    end, 'lazy: unknown field "evnt"')
    t.raises(function()
      spec.from_table(base({ variants = { full = { lazy = { filetype = "lua" } } } }))
    end, 'variants.full.lazy: unknown field "filetype"')
  end)

  t.test("validate: opts is only allowed inside variants", function()
    t.raises(function()
      spec.from_table(base({ opts = {} }))
    end, 'spec: unknown field "opts"')
  end)

  t.test("validate: field types and dependency format", function()
    t.raises(function()
      spec.from_table(base({ build = 1, dependencies = { "plenary" }, targets = { "packer" } }))
    end, "build: expected a non-empty string", 'dependencies[1]: expected "owner/name"', 'unknown target "packer"')
  end)

  t.test("validate: reports every error at once", function()
    local err = t.raises(function()
      spec.from_table({ foo = 1, bar = 2 })
    end, "repo: required", '"bar"', '"foo"', "variants:")
    t.ok(err:find("invalid spec", 1, true))
  end)

  t.test("main: defaults from the repo name", function()
    local cases = {
      ["owner/plugin.nvim"] = "plugin",
      ["owner/nvim-plugin"] = "plugin",
      ["owner/plugin-nvim"] = "plugin",
      ["owner/plugin.lua"] = "plugin",
      ["owner/plugin"] = "plugin",
      ["nvim-telescope/telescope.nvim"] = "telescope",
      ["owner/mini.nvim"] = "mini",
    }
    for repo, main in pairs(cases) do
      t.eq(main, spec.default_main(repo), repo)
    end
  end)

  t.test("main: explicit main wins and is flagged", function()
    local r = spec.from_table(base({ main = "custom" })).variants.minimal
    t.eq("custom", r.main)
    t.eq(false, r.main_is_default)
    local d = spec.from_table(base()).variants.minimal
    t.eq("plugin", d.main)
    t.eq(true, d.main_is_default)
  end)

  t.test("variants: merge over top-level fields", function()
    local r = spec.from_table(base({
      branch = "main",
      build = "make",
      lazy = { event = "VeryLazy", cmd = "Foo" },
      variants = {
        minimal = { opts = {} },
        full = { opts = { a = 1 }, branch = "dev", lazy = { ft = "lua" }, main = "other" },
      },
    }))
    t.eq({ "minimal", "full" }, r.names)
    local min, full = r.variants.minimal, r.variants.full
    t.eq("main", min.branch)
    t.eq("make", min.build)
    t.eq({ event = "VeryLazy", cmd = "Foo" }, min.lazy)
    t.eq("plugin", min.main)
    t.eq("dev", full.branch)
    t.eq("make", full.build)
    t.eq({ ft = "lua" }, full.lazy, "variant lazy replaces the top-level table")
    t.eq({ a = 1 }, full.opts)
    t.eq("other", full.main)
  end)

  t.test("variants: resolved copies are independent", function()
    local raw = base({ dependencies = { "a/b" }, variants = { x = {}, y = {} } })
    local r = spec.from_table(raw)
    r.variants.x.dependencies[1] = "changed/repo"
    t.eq("a/b", r.variants.y.dependencies[1])
    t.eq("a/b", raw.dependencies[1])
    t.eq({}, r.variants.x.opts, "opts defaults to {}")
    t.eq(spec.TARGETS, r.variants.x.targets, "targets default to all")
  end)

  t.test("load_file: spec runs sandboxed", function()
    local path = vim.fn.tempname() .. ".lua"
    local f = assert(io.open(path, "w"))
    f:write("return { repo = vim and 'x' or 'owner/p', os = os ~= nil, variants = { m = {} } }")
    f:close()
    local raw = spec.load_file(path)
    os.remove(path)
    t.eq("owner/p", raw.repo, "vim global is not visible")
    t.eq(false, raw.os, "os global is not visible")
  end)

  t.test("load: fixture spec resolves", function()
    local r = spec.load(t.root .. "/fixture/install.spec.lua")
    t.eq({ "minimal", "full" }, r.names)
    t.eq("fixture", r.variants.full.main)
  end)

  t.test("variant order: minimal first by default, then alphabetical", function()
    local r = spec.from_table({ repo = "a/b.nvim", variants = { full = {}, minimal = {}, alt = {} } })
    t.eq({ "minimal", "alt", "full" }, r.names)
  end)

  t.test("variant order: variant_order puts listed names first", function()
    local r = spec.from_table({
      repo = "a/b.nvim",
      variant_order = { "full" },
      variants = { full = {}, minimal = {}, alt = {} },
    })
    t.eq({ "full", "minimal", "alt" }, r.names)
    t.eq(nil, r.variants.full.variant_order)
  end)

  t.test("variant order: unknown, duplicate and per-variant use are errors", function()
    t.raises(function()
      spec.from_table({ repo = "a/b.nvim", variant_order = { "nope", "m", "m" }, variants = { m = {} } })
    end, 'variant_order[1]: no variant named "nope"', 'variant_order[3]: "m" is listed twice')
    t.raises(function()
      spec.from_table({ repo = "a/b.nvim", variants = { m = { variant_order = { "m" } } } })
    end, 'variants.m: unknown field "variant_order"')
  end)
end

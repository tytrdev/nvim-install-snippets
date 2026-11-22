-- vim.pack (built into Neovim): vim.pack.add() with src/version and the
-- dependencies, then require(main).setup(opts). Build runs from a PackChanged
-- autocmd. No lazy-loading.

local gen = require("install_snippets.luagen")
local mapping = require("install_snippets.mapping")
local version = require("install_snippets.version")

local M = {
  name = "vim.pack",
  comment = "--",
  title = "vim.pack",
  url = "https://neovim.io/doc/user/pack.html#vim.pack",
}

function M.summary()
  return "Built into Neovim 0.12+. Loads at startup."
end

local function url(repo)
  return "https://github.com/" .. repo
end

local NO_LAZY = mapping.unsupported("lazy-loading not supported by vim.pack; loads at startup")

M.fields = {
  repo = function(value, _, out)
    out.src = url(value)
  end,
  -- vim.pack takes a vim.version.range() object for ranges, a string for tags.
  version = function(value, _, out)
    if version.is_range(value) then
      out.version = ("vim.version.range(%s)"):format(gen.str(value))
    else
      out.version = gen.str(value)
    end
  end,
  branch = function(value, _, out)
    out.version = gen.str(value)
  end,
  dependencies = function(value, _, out)
    for _, dep in ipairs(value) do
      out.deps[#out.deps + 1] = url(dep)
    end
  end,
  build = function(value, spec, out)
    local name = spec.repo:match("/(.+)$")
    out.pre[#out.pre + 1] = table.concat({
      'vim.api.nvim_create_autocmd("PackChanged", {',
      "  callback = function(ev)",
      "    local name, kind = ev.data.spec.name, ev.data.kind",
      ('    if name == %s and (kind == "install" or kind == "update") then'):format(gen.str(name)),
      ('      vim.system({ "sh", "-c", %s }, { cwd = ev.data.path }):wait()'):format(gen.str(value)),
      "    end",
      "  end,",
      "})",
    }, "\n")
  end,
  ["lazy.event"] = NO_LAZY,
  ["lazy.cmd"] = NO_LAZY,
  ["lazy.ft"] = NO_LAZY,
  ["lazy.keys"] = NO_LAZY,
  main = function(value, _, out)
    out.main = value
  end,
  opts = function(value, _, out)
    out.opts = gen.value(value, 0, "opts")
  end,
  config = function(value, _, out)
    out.post = gen.reindent(value, 0)
  end,
}

function M.new()
  return { deps = {}, pre = {}, post = {} }
end

function M.finish(out)
  local lines = {}
  for _, c in ipairs(out.comments) do
    lines[#lines + 1] = c
  end
  for _, block in ipairs(out.pre) do
    lines[#lines + 1] = block
  end
  lines[#lines + 1] = "vim.pack.add({"
  for _, dep in ipairs(out.deps) do
    lines[#lines + 1] = "  " .. gen.str(dep) .. ","
  end
  if out.version then
    lines[#lines + 1] = ("  { src = %s, version = %s },"):format(gen.str(out.src), out.version)
  else
    lines[#lines + 1] = "  " .. gen.str(out.src) .. ","
  end
  lines[#lines + 1] = "})"
  lines[#lines + 1] = ("require(%s).setup(%s)"):format(gen.str(out.main), out.opts)
  for _, line in ipairs(out.post) do
    lines[#lines + 1] = line
  end
  return table.concat(lines, "\n") .. "\n"
end

return M

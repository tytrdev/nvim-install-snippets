-- Public API: load a spec and render snippets per target and variant.

local mapping = require("install_snippets.mapping")
local spec = require("install_snippets.spec")

local M = {}

M.targets = {
  ["lazy"] = require("install_snippets.targets.lazy"),
  ["vim.pack"] = require("install_snippets.targets.vim_pack"),
  ["vim-plug"] = require("install_snippets.targets.vim_plug"),
  ["mini.deps"] = require("install_snippets.targets.mini_deps"),
}

function M.target(name)
  local t = M.targets[name]
  if not t then
    error(("unknown target %q"):format(tostring(name)), 0)
  end
  return t
end

-- Renders one target for one resolved variant.
function M.render(target_name, resolved_variant)
  return mapping.render(M.target(target_name), resolved_variant)
end

-- Loads a spec file and returns the resolved form (see spec.resolve).
function M.load(path)
  return spec.load(path)
end

return M

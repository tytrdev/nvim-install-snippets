-- Classifies a spec `version` as a semver range or a concrete tag.
--
-- Ranges use the syntax of vim.version.range() / lazy.nvim: operators
-- (^ ~ < > = *), "x" wildcards, hyphen ranges, or a partial version such as
-- "1" or "1.2". Anything else ("v1.2.3", "1.2.3", "stable") is a tag.
--
-- Managers that only check out a concrete ref (vim-plug, mini.deps) can't
-- follow a range. Resolving one to a tag would need the network at generate
-- time, which breaks the speed budget and makes `check` flaky, so those
-- targets emit the closest equivalent (the default branch) plus a comment.

local M = {}

function M.is_range(v)
  if v:find("[%^~<>=*|]") or v:find("%s") then
    return true
  end
  local core = v:gsub("^v", "")
  if core:find("^%d+$") or core:find("^%d+%.%d+$") then
    return true
  end
  if core:find("^%d+%.[xX]") or core:find("^%d+%.%d+%.[xX]$") or core:find("^[xX]$") then
    return true
  end
  return false
end

return M

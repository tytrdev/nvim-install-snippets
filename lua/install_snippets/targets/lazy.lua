-- lazy.nvim: every spec field maps directly onto a plugin spec table.

local gen = require("install_snippets.luagen")
local mapping = require("install_snippets.mapping")
local version = require("install_snippets.version")

local M = { name = "lazy", comment = "--", title = "lazy.nvim", url = "https://github.com/folke/lazy.nvim" }

function M.summary(spec)
  local t = mapping.trigger_list(spec, { "event", "ft", "cmd", "keys" })
  return t and ("Lazy-loads on " .. t:format("and") .. ".") or "Loads at startup."
end

local function field(key)
  return function(value, _, out)
    out.items[#out.items + 1] = key .. " = " .. gen.value(value, 1, key)
  end
end

M.fields = {
  repo = function(value, _, out)
    out.items[#out.items + 1] = gen.str(value)
  end,
  -- lazy.nvim takes ranges in `version` and concrete tags in `tag`.
  version = function(value, spec, out)
    field(version.is_range(value) and "version" or "tag")(value, spec, out)
  end,
  branch = field("branch"),
  dependencies = field("dependencies"),
  build = field("build"),
  ["lazy.event"] = field("event"),
  ["lazy.cmd"] = field("cmd"),
  ["lazy.ft"] = field("ft"),
  ["lazy.keys"] = field("keys"),
  -- lazy.nvim infers `main` itself, so only emit it when the author set it.
  main = function(value, spec, out)
    if not spec.main_is_default then
      field("main")(value, spec, out)
    end
  end,
  opts = field("opts"),
  config = function(value, spec, out)
    local lines = { "config = function(_, opts)", gen.INDENT:rep(2) .. ("require(%s).setup(opts)"):format(gen.str(spec.main)) }
    for _, line in ipairs(gen.reindent(value, 2)) do
      lines[#lines + 1] = line
    end
    lines[#lines + 1] = gen.INDENT .. "end"
    out.items[#out.items + 1] = table.concat(lines, "\n")
  end,
}

function M.new()
  return { items = {} }
end

function M.finish(out)
  local lines = {}
  for _, c in ipairs(out.comments) do
    lines[#lines + 1] = c
  end
  lines[#lines + 1] = "{"
  for _, item in ipairs(out.items) do
    lines[#lines + 1] = gen.INDENT .. item .. ","
  end
  lines[#lines + 1] = "}"
  return table.concat(lines, "\n") .. "\n"
end

return M

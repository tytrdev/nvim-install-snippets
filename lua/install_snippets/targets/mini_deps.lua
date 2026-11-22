-- mini.deps: MiniDeps.add() with source, depends, checkout and a
-- post_checkout hook for the build step, then require(main).setup(opts).

local gen = require("install_snippets.luagen")
local mapping = require("install_snippets.mapping")
local version = require("install_snippets.version")

local M = { name = "mini.deps", comment = "--", title = "mini.deps", url = "https://github.com/nvim-mini/mini.deps" }

function M.summary(spec)
  local lazy = spec.lazy and next(spec.lazy) ~= nil
  return lazy and "Deferred until after startup." or "Loads at startup."
end

local function shift(lines, n)
  local pad = (" "):rep(n)
  local res = {}
  for _, line in ipairs(lines) do
    for l in (line .. "\n"):gmatch("(.-)\n") do
      res[#res + 1] = l == "" and "" or pad .. l
    end
  end
  return res
end

-- mini.deps has no trigger-based loading. Any lazy trigger wraps add() and
-- setup() in MiniDeps.later(), which defers them until after startup.
local LATER = mapping.unsupported(
  "lazy triggers not supported by mini.deps; deferred with MiniDeps.later() instead",
  function(_, _, out)
    out.later = true
  end
)

M.fields = {
  repo = function(value, _, out)
    out.items[#out.items + 1] = "source = " .. gen.str(value)
  end,
  version = function(value, _, out)
    if version.is_range(value) then
      mapping.note(out, ("version range %s not supported by mini.deps; tracks default branch"):format(value))
    else
      out.items[#out.items + 1] = "checkout = " .. gen.str(value)
    end
  end,
  branch = function(value, _, out)
    out.items[#out.items + 1] = "checkout = " .. gen.str(value)
  end,
  dependencies = function(value, _, out)
    out.items[#out.items + 1] = "depends = " .. gen.value(value, 1, "dependencies")
  end,
  -- post_checkout alone skips the first install, so both hooks run the build.
  build = function(value, _, out)
    out.pre[#out.pre + 1] = table.concat({
      "local function build(params)",
      ('  vim.system({ "sh", "-c", %s }, { cwd = params.path }):wait()'):format(gen.str(value)),
      "end",
    }, "\n")
    out.items[#out.items + 1] = "hooks = { post_install = build, post_checkout = build }"
  end,
  ["lazy.event"] = LATER,
  ["lazy.cmd"] = LATER,
  ["lazy.ft"] = LATER,
  ["lazy.keys"] = LATER,
  main = function(value, _, out)
    out.main = value
  end,
  opts = function(value, _, out)
    out.setup = gen.value(value, 0, "opts")
  end,
  config = function(value, _, out)
    out.post = gen.reindent(value, 0)
  end,
}

function M.new()
  return { items = {}, pre = {}, post = {} }
end

function M.finish(out)
  local lines = {}
  for _, c in ipairs(out.comments) do
    lines[#lines + 1] = c
  end
  local body = {}
  for _, block in ipairs(out.pre) do
    body[#body + 1] = block
  end
  body[#body + 1] = "MiniDeps.add({"
  for _, item in ipairs(out.items) do
    body[#body + 1] = "  " .. item .. ","
  end
  body[#body + 1] = "})"
  body[#body + 1] = ("require(%s).setup(%s)"):format(gen.str(out.main), out.setup)
  for _, line in ipairs(out.post) do
    body[#body + 1] = line
  end
  if out.later then
    lines[#lines + 1] = "MiniDeps.later(function()"
    for _, line in ipairs(shift(body, 2)) do
      lines[#lines + 1] = line
    end
    lines[#lines + 1] = "end)"
  else
    for _, line in ipairs(body) do
      lines[#lines + 1] = line
    end
  end
  return table.concat(lines, "\n") .. "\n"
end

return M

-- vim-plug: Plug lines in Vimscript (tag, branch, do, on, for), then a
-- `lua << EOF` block that runs setup. event and keys are unsupported.

local gen = require("install_snippets.luagen")
local mapping = require("install_snippets.mapping")
local version = require("install_snippets.version")

local M = { name = "vim-plug", comment = '"', title = "vim-plug", url = "https://github.com/junegunn/vim-plug" }

function M.summary(spec)
  local t = mapping.trigger_list(spec, { "ft", "cmd" })
  return t and ("Loads on " .. t:format("or") .. ".") or "Loads at startup."
end

local function vstr(s)
  return "'" .. s:gsub("'", "''") .. "'"
end

local function vlist(v)
  if type(v) == "string" then
    return vstr(v)
  end
  local parts = {}
  for _, s in ipairs(v) do
    parts[#parts + 1] = vstr(s)
  end
  return "[" .. table.concat(parts, ", ") .. "]"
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

local function opt(key, render)
  return function(value, _, out)
    out.opts[#out.opts + 1] = vstr(key) .. ": " .. render(value)
  end
end

M.fields = {
  repo = function(value, _, out)
    out.repo = value
  end,
  version = function(value, spec, out)
    if version.is_range(value) then
      mapping.note(out, ("version range %s not supported by vim-plug; tracks default branch"):format(value))
    else
      opt("tag", vstr)(value, spec, out)
    end
  end,
  branch = opt("branch", vstr),
  dependencies = function(value, _, out)
    for _, dep in ipairs(value) do
      out.deps[#out.deps + 1] = dep
    end
  end,
  build = opt("do", vstr),
  ["lazy.event"] = mapping.unsupported("event triggers not supported by vim-plug; loads at startup or on cmd/ft"),
  -- With `on`/`for` the plugin is off the runtimepath until it loads, so setup
  -- waits for the `User <name>` autocmd vim-plug fires after loading it.
  ["lazy.cmd"] = function(value, spec, out)
    out.deferred = true
    opt("on", vlist)(value, spec, out)
  end,
  ["lazy.ft"] = function(value, spec, out)
    out.deferred = true
    opt("for", vlist)(value, spec, out)
  end,
  ["lazy.keys"] = mapping.unsupported("key triggers not supported by vim-plug; loads at startup or on cmd/ft"),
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
  return { deps = {}, opts = {}, post = {} }
end

function M.finish(out)
  local lines = {}
  for _, c in ipairs(out.comments) do
    lines[#lines + 1] = c
  end
  lines[#lines + 1] = "call plug#begin()"
  for _, dep in ipairs(out.deps) do
    lines[#lines + 1] = "Plug " .. vstr(dep)
  end
  local plug = "Plug " .. vstr(out.repo)
  if #out.opts > 0 then
    plug = plug .. ", { " .. table.concat(out.opts, ", ") .. " }"
  end
  lines[#lines + 1] = plug
  lines[#lines + 1] = "call plug#end()"
  lines[#lines + 1] = ""
  lines[#lines + 1] = "lua << EOF"
  local setup = { ("require(%s).setup(%s)"):format(gen.str(out.main), out.setup) }
  for _, line in ipairs(out.post) do
    setup[#setup + 1] = line
  end
  if out.deferred then
    -- vim-plug only defers plugins that have a plugin/ dir; Lua-only plugins
    -- go on the runtimepath at startup and never fire the User event.
    lines[#lines + 1] = "local function setup()"
    for _, line in ipairs(shift(setup, 2)) do
      lines[#lines + 1] = line
    end
    lines[#lines + 1] = "end"
    lines[#lines + 1] = "-- vim-plug loads plugins without a plugin/ dir at startup, so set up now if possible"
    lines[#lines + 1] = ("if pcall(require, %s) then"):format(gen.str(out.main))
    lines[#lines + 1] = "  setup()"
    lines[#lines + 1] = "else"
    lines[#lines + 1] = ('  vim.api.nvim_create_autocmd("User", { pattern = %s, once = true, callback = setup })'):format(
      gen.str(out.repo:match("/(.+)$"))
    )
    lines[#lines + 1] = "end"
  else
    for _, line in ipairs(setup) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = "EOF"
  return table.concat(lines, "\n") .. "\n"
end

return M

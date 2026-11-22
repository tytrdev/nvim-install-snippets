-- Generic driver for per-target mapping tables.
--
-- A target module returns:
--   name     string
--   comment  line-comment prefix for the output language ("--" or "\"")
--   fields   table mapping every entry of M.FIELDS to one of:
--              function(value, spec, out)         an emitter
--              M.unsupported(comment, fallback?)  closest equivalent + comment
--              M.todo(note)                       not implemented yet (raises if used)
--   new(spec)        -> out   per-snippet builder state
--   finish(out, spec) -> string
--
-- The driver visits fields in M.FIELDS order so output is stable.

local M = {}

-- Every spec field a target must account for, in emit order. `targets` and
-- `variants` are meta fields and never reach an emitter.
M.FIELDS = {
  "repo",
  "version",
  "branch",
  "dependencies",
  "build",
  "lazy.event",
  "lazy.cmd",
  "lazy.ft",
  "lazy.keys",
  "main",
  "opts",
  "config",
}

-- Fields whose emitter runs even when the value is nil (they always resolve).
local ALWAYS = { repo = true, main = true, opts = true }

local UNSUPPORTED = setmetatable({}, { __tostring = function() return "unsupported" end })
local TODO = setmetatable({}, { __tostring = function() return "todo" end })

function M.unsupported(comment, fallback)
  assert(type(comment) == "string" and comment ~= "", "unsupported() needs a one-line comment")
  assert(not comment:find("\n"), "unsupported() comment must be one line")
  return { kind = UNSUPPORTED, comment = comment, fallback = fallback }
end

function M.todo(note)
  return { kind = TODO, note = note }
end

-- Adds a one-line comment to the snippet, once per distinct text. Emitters use
-- it when support depends on the value (e.g. a version range vs. a tag).
function M.note(out, comment)
  assert(not comment:find("\n"), "note() comment must be one line")
  if not out.seen[comment] then
    out.seen[comment] = true
    out.comments[#out.comments + 1] = out.comment_prefix .. " " .. comment
  end
end

-- Names the lazy triggers a spec uses, for README summaries. Returns a
-- format string with one %s for the conjunction, or nil when there are none:
-- "<code>ft</code>, <code>cmd</code> %s keys"
function M.trigger_list(spec, kinds)
  local used = {}
  for _, k in ipairs(kinds) do
    if spec.lazy and spec.lazy[k] ~= nil then
      used[#used + 1] = k == "event" and "events" or k == "keys" and "keys" or ("<code>%s</code>"):format(k)
    end
  end
  if #used == 0 then
    return nil
  end
  if #used == 1 then
    return (used[1]:gsub("%%", "%%%%"))
  end
  return table.concat(used, ", ", 1, #used - 1) .. " %s " .. used[#used]
end

function M.is_unsupported(entry)
  return type(entry) == "table" and entry.kind == UNSUPPORTED
end

function M.is_todo(entry)
  return type(entry) == "table" and entry.kind == TODO
end

local function get(spec, field)
  local value = spec
  for part in field:gmatch("[^.]+") do
    if type(value) ~= "table" then
      return nil
    end
    value = value[part]
  end
  return value
end

-- Returns a list of problems with a target's mapping table (empty if complete).
function M.check(target)
  local errs = {}
  local name = target.name or "?"
  local fields = target.fields or {}
  local known = {}
  for _, field in ipairs(M.FIELDS) do
    known[field] = true
    local entry = fields[field]
    if entry == nil then
      errs[#errs + 1] = ('target "%s": mapping table has no entry for field "%s"'):format(name, field)
    elseif not (type(entry) == "function" or M.is_unsupported(entry) or M.is_todo(entry)) then
      errs[#errs + 1] = ('target "%s": entry for "%s" must be an emitter, unsupported() or todo()'):format(
        name,
        field
      )
    end
  end
  for field in pairs(fields) do
    if not known[field] then
      errs[#errs + 1] = ('target "%s": mapping table has unknown field "%s"'):format(name, tostring(field))
    end
  end
  for _, fn in ipairs({ "new", "finish" }) do
    if type(target[fn]) ~= "function" then
      errs[#errs + 1] = ('target "%s": missing function %s()'):format(name, fn)
    end
  end
  return errs
end

function M.assert_complete(target)
  local errs = M.check(target)
  if #errs > 0 then
    error(table.concat(errs, "\n"), 0)
  end
end

-- Renders one resolved variant for one target.
function M.render(target, spec)
  M.assert_complete(target)
  local out = target.new(spec)
  out.comments = out.comments or {}
  out.seen = out.seen or {}
  out.comment_prefix = target.comment
  for _, field in ipairs(M.FIELDS) do
    local value = get(spec, field)
    if value ~= nil or ALWAYS[field] then
      local entry = target.fields[field]
      if type(entry) == "function" then
        entry(value, spec, out)
      elseif M.is_unsupported(entry) then
        M.note(out, entry.comment)
        if entry.fallback then
          entry.fallback(value, spec, out)
        end
      else
        error(
          ('target "%s": field "%s" is not implemented yet (TODO: %s)'):format(target.name, field, entry.note or ""),
          0
        )
      end
    end
  end
  return target.finish(out, spec)
end

return M

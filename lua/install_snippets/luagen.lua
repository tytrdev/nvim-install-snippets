-- Renders plain Lua values as hand-written-looking Lua source.
-- Rules: 2-space indent, trailing commas, double-quoted strings, array part
-- first then hash keys sorted. Tables with an array part and only scalar
-- values are kept on one line when short; pure maps always go multi-line.

local M = {}

M.INDENT = "  "
local INLINE_MAX = 72

local KEYWORDS = {}
for kw in
  ([[and break do else elseif end false for function goto if in local nil not or repeat return then true until while]]):gmatch(
    "%S+"
  )
do
  KEYWORDS[kw] = true
end

local ESCAPES = { ["\\"] = "\\\\", ['"'] = '\\"', ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

function M.str(s)
  return '"'
    .. s:gsub('[%c\\"]', function(c)
      return ESCAPES[c] or string.format("\\%03d", c:byte())
    end)
    .. '"'
end

function M.is_ident(s)
  return type(s) == "string" and s:match("^[%a_][%w_]*$") ~= nil and not KEYWORDS[s]
end

local function key_src(k)
  if M.is_ident(k) then
    return k
  elseif type(k) == "string" then
    return "[" .. M.str(k) .. "]"
  end
  return "[" .. tostring(k) .. "]"
end

local function scalar(v, path)
  local t = type(v)
  if t == "string" then
    return M.str(v)
  elseif t == "boolean" then
    return tostring(v)
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      error(("%s: cannot render non-finite number"):format(path), 0)
    end
    if v == math.floor(v) and math.abs(v) < 2 ^ 53 then
      return string.format("%d", v)
    end
    return string.format("%.17g", v)
  end
  return nil
end

-- Splits a table into its array part (1..n) and sorted remaining keys.
local function split(tbl, path)
  local n = 0
  while tbl[n + 1] ~= nil do
    n = n + 1
  end
  local keys = {}
  for k in pairs(tbl) do
    local kt = type(k)
    if kt == "number" then
      if not (k == math.floor(k) and k >= 1 and k <= n) then
        keys[#keys + 1] = k
      end
    elseif kt == "string" then
      keys[#keys + 1] = k
    else
      error(("%s: unsupported key type %s"):format(path, kt), 0)
    end
  end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then
      return ta == "number"
    end
    return a < b
  end)
  return n, keys
end

-- Renders `v` as Lua source. `level` is the indent level of the line the
-- value starts on; continuation lines are indented relative to it.
function M.value(v, level, path)
  level = level or 0
  path = path or "value"
  local s = scalar(v, path)
  if s then
    return s
  end
  if type(v) ~= "table" then
    error(("%s: cannot render a %s as Lua"):format(path, type(v)), 0)
  end

  local n, keys = split(v, path)
  if n == 0 and #keys == 0 then
    return "{}"
  end

  -- Inline form: has an array part, every value scalar, short enough.
  if n > 0 then
    local parts, ok = {}, true
    for i = 1, n do
      local p = scalar(v[i], path)
      if not p then
        ok = false
        break
      end
      parts[#parts + 1] = p
    end
    for _, k in ipairs(keys) do
      if not ok then
        break
      end
      local p = scalar(v[k], path)
      if not p then
        ok = false
        break
      end
      parts[#parts + 1] = key_src(k) .. " = " .. p
    end
    if ok then
      local inline = "{ " .. table.concat(parts, ", ") .. " }"
      if #inline + #M.INDENT * level <= INLINE_MAX then
        return inline
      end
    end
  end

  local pad = M.INDENT:rep(level + 1)
  local lines = { "{" }
  for i = 1, n do
    lines[#lines + 1] = pad .. M.value(v[i], level + 1, path .. "[" .. i .. "]") .. ","
  end
  for _, k in ipairs(keys) do
    local sub = path .. (M.is_ident(k) and ("." .. k) or ("[" .. tostring(k) .. "]"))
    lines[#lines + 1] = pad .. key_src(k) .. " = " .. M.value(v[k], level + 1, sub) .. ","
  end
  lines[#lines + 1] = M.INDENT:rep(level) .. "}"
  return table.concat(lines, "\n")
end

-- Strips the common leading whitespace and surrounding blank lines from a
-- block of raw Lua, then indents every non-empty line to `level`.
function M.reindent(src, level)
  local lines = {}
  for line in (src .. "\n"):gmatch("(.-)\r?\n") do
    lines[#lines + 1] = (line:gsub("%s+$", ""))
  end
  while #lines > 0 and lines[1] == "" do
    table.remove(lines, 1)
  end
  while #lines > 0 and lines[#lines] == "" do
    table.remove(lines)
  end
  local common
  for _, line in ipairs(lines) do
    if line ~= "" then
      local ws = line:match("^%s*")
      if not common or #ws < #common then
        common = ws
      end
    end
  end
  local pad = M.INDENT:rep(level)
  for i, line in ipairs(lines) do
    lines[i] = line == "" and "" or pad .. line:sub(#(common or "") + 1)
  end
  return lines
end

return M

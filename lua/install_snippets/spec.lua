-- Loads, validates and resolves install.spec.lua.

local M = {}

M.TARGETS = { "lazy", "vim.pack", "vim-plug", "mini.deps" }
local KNOWN_TARGET = {}
for _, t in ipairs(M.TARGETS) do
  KNOWN_TARGET[t] = true
end

local REPO_PATTERN = "^[%w._-]+/[%w._-]+$"

local function fmt_path(path, key)
  return path == "" and key or (path .. "." .. key)
end

local function is_list(v)
  if type(v) ~= "table" then
    return false
  end
  local n = 0
  for _ in pairs(v) do
    n = n + 1
  end
  for i = 1, n do
    if v[i] == nil then
      return false
    end
  end
  return true
end

-- Validators append messages to `errs` and return nothing.
local check = {}

function check.string(v, path, errs)
  if type(v) ~= "string" or v == "" then
    errs[#errs + 1] = ("%s: expected a non-empty string, got %s"):format(path, type(v) == "string" and '""' or type(v))
  end
end

function check.repo(v, path, errs)
  if type(v) ~= "string" or not v:match(REPO_PATTERN) then
    errs[#errs + 1] = ('%s: expected "owner/name", got %s'):format(path, type(v) == "string" and ("%q"):format(v) or type(v))
  end
end

function check.repo_list(v, path, errs)
  if not is_list(v) then
    errs[#errs + 1] = ('%s: expected a list of "owner/name" strings'):format(path)
    return
  end
  for i, dep in ipairs(v) do
    check.repo(dep, ("%s[%d]"):format(path, i), errs)
  end
end

function check.table(v, path, errs)
  if type(v) ~= "table" then
    errs[#errs + 1] = ("%s: expected a table, got %s"):format(path, type(v))
  end
end

local function string_or_list(v, path, errs, item_ok, what)
  if type(v) == "string" then
    return
  end
  if is_list(v) and #v > 0 then
    for i, item in ipairs(v) do
      if not item_ok(item) then
        errs[#errs + 1] = ("%s[%d]: expected %s, got %s"):format(path, i, what, type(item))
      end
    end
    return
  end
  errs[#errs + 1] = ("%s: expected a string or a non-empty list of %ss"):format(path, what)
end

local function is_string(x)
  return type(x) == "string"
end

local function is_key(x)
  -- A lazy.nvim-style key spec: "<lhs>" or { "<lhs>", rhs?, mode = ..., desc = ... }.
  return type(x) == "string" or (type(x) == "table" and type(x[1]) == "string")
end

local LAZY_FIELDS = {
  event = function(v, p, e)
    string_or_list(v, p, e, is_string, "string")
  end,
  cmd = function(v, p, e)
    string_or_list(v, p, e, is_string, "string")
  end,
  ft = function(v, p, e)
    string_or_list(v, p, e, is_string, "string")
  end,
  keys = function(v, p, e)
    string_or_list(v, p, e, is_key, "key spec")
  end,
}

function check.lazy(v, path, errs)
  if type(v) ~= "table" then
    errs[#errs + 1] = ("%s: expected a table, got %s"):format(path, type(v))
    return
  end
  for k, sub in pairs(v) do
    local fn = LAZY_FIELDS[k]
    if fn then
      fn(sub, fmt_path(path, k), errs)
    else
      errs[#errs + 1] = ('%s: unknown field "%s" (allowed: cmd, event, ft, keys)'):format(path, tostring(k))
    end
  end
end

function check.targets(v, path, errs)
  if not is_list(v) or #v == 0 then
    errs[#errs + 1] = ("%s: expected a non-empty list of target names"):format(path)
    return
  end
  for i, t in ipairs(v) do
    if not KNOWN_TARGET[t] then
      errs[#errs + 1] = ("%s[%d]: unknown target %s (known: %s)"):format(
        path,
        i,
        type(t) == "string" and ("%q"):format(t) or type(t),
        table.concat(M.TARGETS, ", ")
      )
    end
  end
end

-- Fields allowed at the top level. `variants` is handled separately.
M.FIELDS = {
  repo = check.repo,
  main = check.string,
  version = check.string,
  branch = check.string,
  dependencies = check.repo_list,
  build = check.string,
  lazy = check.lazy,
  config = check.string,
  targets = check.targets,
}

-- Fields allowed inside a variant: every top-level field plus `opts`.
M.VARIANT_FIELDS = { opts = check.table }
for k, fn in pairs(M.FIELDS) do
  M.VARIANT_FIELDS[k] = fn
end

-- Top-level only: the order variants appear in the README. Listed names come
-- first; the rest follow with "minimal" first, then alphabetical.
function check.variant_order(v, path, errs)
  if not is_list(v) or #v == 0 then
    errs[#errs + 1] = ("%s: expected a non-empty list of variant names"):format(path)
    return
  end
  local seen = {}
  for i, name in ipairs(v) do
    if type(name) ~= "string" then
      errs[#errs + 1] = ("%s[%d]: expected a variant name, got %s"):format(path, i, type(name))
    elseif seen[name] then
      errs[#errs + 1] = ('%s[%d]: "%s" is listed twice'):format(path, i, name)
    end
    seen[name] = true
  end
end
M.FIELDS.variant_order = check.variant_order

-- Top-level only: how the README section is laid out.
--   layout   "accordion" (default) or "tabs"
--   default  the target shown up top (default: the first target)
--   dir      where tabs layout writes its pages (default: "docs/install")
M.LAYOUTS = { accordion = true, tabs = true }
function check.readme(v, path, errs)
  if type(v) ~= "table" then
    errs[#errs + 1] = ("%s: expected a table, got %s"):format(path, type(v))
    return
  end
  for k, val in pairs(v) do
    if k == "layout" then
      if not M.LAYOUTS[val] then
        errs[#errs + 1] = ('%s.layout: expected "accordion" or "tabs", got %s'):format(path, vim.inspect(val))
      end
    elseif k == "default" then
      if not KNOWN_TARGET[val] then
        errs[#errs + 1] = ("%s.default: unknown target %s (known: %s)"):format(
          path,
          vim.inspect(val),
          table.concat(M.TARGETS, ", ")
        )
      end
    elseif k == "dir" then
      if type(val) ~= "string" or val == "" or val:find("^/") or val:find("%.%.") then
        errs[#errs + 1] = ("%s.dir: expected a relative path inside the repo"):format(path)
      end
    else
      errs[#errs + 1] = ('%s: unknown field "%s" (allowed: default, dir, layout)'):format(path, tostring(k))
    end
  end
end
M.FIELDS.readme = check.readme

-- Variant only: the toggle text for a non-first variant in the README.
M.VARIANT_FIELDS.label = check.string

-- Fields that apply to the whole spec and never reach a resolved variant.
local SPEC_ONLY = { variant_order = true, readme = true }

local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b)
    return tostring(a) < tostring(b)
  end)
  return keys
end

local function allowed_list(fields, extra)
  local names = sorted_keys(fields)
  if extra then
    names[#names + 1] = extra
    table.sort(names)
  end
  return table.concat(names, ", ")
end

local function check_fields(tbl, fields, path, errs, extra)
  for _, k in ipairs(sorted_keys(tbl)) do
    local fn = fields[k]
    if fn then
      fn(tbl[k], fmt_path(path, k), errs)
    elseif k ~= extra then
      errs[#errs + 1] = ('%s: unknown field "%s" (allowed: %s)'):format(
        path == "" and "spec" or path,
        tostring(k),
        allowed_list(fields, extra)
      )
    end
  end
end

-- Returns a list of error strings (empty when the spec is valid).
function M.validate(raw)
  local errs = {}
  if type(raw) ~= "table" then
    return { ("spec: install.spec.lua must return a table, got %s"):format(type(raw)) }
  end
  if raw.repo == nil then
    errs[#errs + 1] = 'repo: required (e.g. repo = "owner/plugin.nvim")'
  end
  check_fields(raw, M.FIELDS, "", errs, "variants")

  local variants = raw.variants
  if variants == nil then
    errs[#errs + 1] = "variants: at least one variant is required (e.g. variants = { minimal = { opts = {} } })"
  elseif type(variants) ~= "table" then
    errs[#errs + 1] = ("variants: expected a table of named variants, got %s"):format(type(variants))
  elseif next(variants) == nil then
    errs[#errs + 1] = "variants: at least one variant is required"
  else
    for _, name in ipairs(sorted_keys(variants)) do
      local path = "variants." .. tostring(name)
      local v = variants[name]
      if type(name) ~= "string" or not name:match("^[%w_-]+$") then
        errs[#errs + 1] = ("variants: variant names must be strings of letters, digits, _ or -, got %s"):format(
          tostring(name)
        )
      elseif type(v) ~= "table" then
        errs[#errs + 1] = ("%s: expected a table, got %s"):format(path, type(v))
      else
        check_fields(v, M.VARIANT_FIELDS, path, errs)
      end
    end
    if is_list(raw.variant_order) then
      for i, name in ipairs(raw.variant_order) do
        if type(name) == "string" and variants[name] == nil then
          errs[#errs + 1] = ('variant_order[%d]: no variant named "%s"'):format(i, name)
        end
      end
    end
  end
  return errs
end

-- Default `main` from the repo name: drop nvim-style affixes.
-- "owner/plugin.nvim" -> "plugin", "owner/nvim-foo" -> "foo", "owner/bar-nvim" -> "bar".
function M.default_main(repo)
  local name = repo:match("/(.+)$") or repo
  local stripped = name:gsub("^nvim%-", ""):gsub("[.-]nvim$", ""):gsub("%.lua$", "")
  return stripped ~= "" and stripped or name
end

local function deep_copy(v)
  if type(v) ~= "table" then
    return v
  end
  local out = {}
  for k, sub in pairs(v) do
    out[k] = deep_copy(sub)
  end
  return out
end

-- Merges each variant over the top-level fields. Variant fields replace the
-- top-level value wholesale (including `lazy`; there is no deep merge).
-- Returns { names = {sorted variant names}, variants = { [name] = resolved } }.
function M.variant_names(raw)
  local names, listed = {}, {}
  for _, name in ipairs(raw.variant_order or {}) do
    names[#names + 1] = name
    listed[name] = true
  end
  local rest = {}
  for _, name in ipairs(sorted_keys(raw.variants)) do
    if not listed[name] then
      rest[#rest + 1] = name
    end
  end
  table.sort(rest, function(a, b)
    if (a == "minimal") ~= (b == "minimal") then
      return a == "minimal"
    end
    return a < b
  end)
  vim.list_extend(names, rest)
  return names
end

function M.resolve(raw)
  local out = { names = M.variant_names(raw), variants = {}, readme = deep_copy(raw.readme or {}) }
  for _, name in ipairs(out.names) do
    local r = {}
    for k in pairs(M.FIELDS) do
      if not SPEC_ONLY[k] then
        r[k] = deep_copy(raw[k])
      end
    end
    for k, v in pairs(raw.variants[name]) do
      r[k] = deep_copy(v)
    end
    r.name = name
    r.opts = r.opts or {}
    r.targets = r.targets or deep_copy(M.TARGETS)
    r.main_is_default = r.main == nil
    r.main = r.main or M.default_main(r.repo)
    out.variants[name] = r
  end
  return out
end

local function format_errors(source, errs)
  return ("%s: invalid spec\n  %s"):format(source, table.concat(errs, "\n  "))
end

-- Evaluates a spec file with no access to the outside world.
function M.load_file(path)
  local chunk, err = loadfile(path)
  if not chunk then
    error(err, 0)
  end
  local env = {
    string = string,
    table = table,
    math = math,
    ipairs = ipairs,
    pairs = pairs,
    next = next,
    select = select,
    tostring = tostring,
    tonumber = tonumber,
    type = type,
    unpack = unpack,
    error = error,
    assert = assert,
  }
  setfenv(chunk, env)
  local ok, result = pcall(chunk)
  if not ok then
    error(("%s: error while evaluating spec: %s"):format(path, tostring(result)), 0)
  end
  return result
end

-- Validates and resolves a raw spec table; raises with every error at once.
function M.from_table(raw, source)
  local errs = M.validate(raw)
  if #errs > 0 then
    error(format_errors(source or "spec", errs), 0)
  end
  local resolved = M.resolve(raw)
  for _, name in ipairs(resolved.names) do
    local v = resolved.variants[name]
    if v.version and v.branch then
      errs[#errs + 1] = ("variants.%s: set version or branch, not both"):format(name)
    end
  end
  if #errs > 0 then
    error(format_errors(source or "spec", errs), 0)
  end
  return resolved
end

function M.load(path)
  return M.from_table(M.load_file(path), path)
end

return M

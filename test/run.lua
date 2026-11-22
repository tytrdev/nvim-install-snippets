-- Minimal test runner: `nvim --clean -l test/run.lua [filter]`.
-- Each test/test_*.lua returns function(t) that registers tests via t.test.
-- Set UPDATE_GOLDEN=1 to rewrite golden files instead of comparing.

local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/test/run%.lua$") or "."
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local filter = arg[1]
local tests = {}
local t = { root = root, update_golden = os.getenv("UPDATE_GOLDEN") == "1" }

function t.test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

function t.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error(
      ("%sexpected:\n%s\ngot:\n%s"):format(msg and (msg .. "\n") or "", vim.inspect(expected), vim.inspect(actual)),
      2
    )
  end
end

function t.ok(cond, msg)
  if not cond then
    error(msg or "expected a truthy value", 2)
  end
end

-- Asserts fn raises and that the message contains every plain-text needle.
function t.raises(fn, ...)
  local ok, err = pcall(fn)
  if ok then
    error("expected an error, but none was raised", 2)
  end
  err = tostring(err)
  for _, needle in ipairs({ ... }) do
    if not err:find(needle, 1, true) then
      error(("error message missing %q:\n%s"):format(needle, err), 2)
    end
  end
  return err
end

function t.read(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  return s
end

function t.golden(path, actual)
  if t.update_golden then
    local f = assert(io.open(path, "wb"))
    f:write(actual)
    f:close()
    return
  end
  local expected = t.read(path)
  if expected == nil then
    error(("missing golden file %s (run with UPDATE_GOLDEN=1)"):format(path), 2)
  end
  if expected ~= actual then
    error(("output differs from %s\n--- expected\n%s--- got\n%s"):format(path, expected, actual), 2)
  end
end

local files = vim.fn.glob(root .. "/test/test_*.lua", false, true)
table.sort(files)
for _, file in ipairs(files) do
  dofile(file)(t)
end

local passed, failed = 0, 0
local start = vim.uv.hrtime()
for _, case in ipairs(tests) do
  if not filter or case.name:find(filter, 1, true) then
    local ok, err = xpcall(case.fn, debug.traceback)
    if ok then
      passed = passed + 1
      io.stdout:write("ok    ", case.name, "\n")
    else
      failed = failed + 1
      io.stdout:write("FAIL  ", case.name, "\n", tostring(err):gsub("\n", "\n      "), "\n")
    end
  end
end
io.stdout:write(("\n%d passed, %d failed (%.1f ms)\n"):format(passed, failed, (vim.uv.hrtime() - start) / 1e6))
os.exit(failed == 0 and 0 or 1)

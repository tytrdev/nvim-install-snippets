-- CLI entry, run as `nvim -l lua/install_snippets/cli.lua <command> ...`.

local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/lua/install_snippets/cli%.lua$") or "."
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

local snippets = require("install_snippets")
local readme = require("install_snippets.readme")

local USAGE = [[
usage: nvim-install-snippets <command> [args]

commands:
  generate [options]               write snippets into the README between the markers
  check [options]                  exit 1 if the README is out of date
  verify [options]                 install each snippet under its pinned manager and check it loads
  print [spec] [target] [variant]  print snippets to stdout

options:
  --spec FILE    spec file (default: install.spec.lua)
  --readme FILE  README to update (default: README.md)
  --lock FILE    manager versions for the compatibility line
                 (default: managers.lock next to this tool)

verify options:
  --plugin DIR   plugin source to install (default: the spec's directory)
  --cache DIR    git mirror cache (default: $XDG_CACHE_HOME/nvim-install-snippets)
  --only TARGET  verify one target
  --keep 1       keep the run directory even when everything passes
]]

local function fail(msg)
  io.stderr:write(msg, "\n")
  os.exit(1)
end

local function cmd_print(path, only_target, only_variant)
  local resolved = snippets.load(path or "install.spec.lua")
  for _, name in ipairs(resolved.names) do
    if not only_variant or only_variant == name then
      local v = resolved.variants[name]
      for _, target in ipairs(v.targets) do
        if not only_target or only_target == target then
          io.stdout:write(("-- [%s / %s]\n"):format(target, name), snippets.render(target, v), "\n")
        end
      end
    end
  end
end

local function read(path)
  local f, err = io.open(path, "rb")
  if not f then
    error(err, 0)
  end
  local text = f:read("*a")
  f:close()
  return text
end

local function parse_opts(args, extra)
  local opts = { spec = "install.spec.lua", readme = "README.md", lock = root .. "/managers.lock" }
  for k, v in pairs(extra or {}) do
    opts[k] = v
  end
  local i = 1
  while i <= #args do
    local key = args[i]:match("^%-%-(%w+)$")
    if not key or opts[key] == nil or args[i + 1] == nil then
      error(("bad option %q\n\n%s"):format(args[i], USAGE), 0)
    end
    opts[key] = args[i + 1]
    i = i + 2
  end
  return opts
end

-- Returns current README text and what it should be.
local function build(opts)
  local resolved = snippets.load(opts.spec)
  local lock
  local ok, text = pcall(read, opts.lock)
  if ok then
    lock = vim.json.decode(text)
  end
  local current = read(opts.readme)
  local section = readme.section(resolved, snippets.render, lock)
  return current, readme.inject(current, section, opts.readme)
end

local function cmd_generate(opts)
  local current, wanted = build(opts)
  if current == wanted then
    io.stdout:write(opts.readme, " is up to date\n")
    return
  end
  local f = assert(io.open(opts.readme, "wb"))
  f:write(wanted)
  f:close()
  io.stdout:write("updated ", opts.readme, "\n")
end

local function cmd_check(opts)
  local current, wanted = build(opts)
  if current ~= wanted then
    fail(("%s is out of date; run `nvim-install-snippets generate`"):format(opts.readme))
  end
end

local function cmd_verify(args)
  local cache = (os.getenv("XDG_CACHE_HOME") or (os.getenv("HOME") .. "/.cache")) .. "/nvim-install-snippets"
  local opts = parse_opts(args, { plugin = false, cache = cache, only = false, keep = false })
  opts.spec = vim.fn.fnamemodify(opts.spec, ":p")
  opts.plugin = vim.fn.fnamemodify(opts.plugin or vim.fs.dirname(opts.spec), ":p"):gsub("/$", "")
  opts.cache = vim.fn.fnamemodify(opts.cache, ":p"):gsub("/$", "")
  local r = require("install_snippets.verify").run(opts)
  for _, job in ipairs(r.jobs) do
    io.stdout:write(("%s  %-10s %-10s %6.0f ms\n"):format(job.ok and "ok  " or "FAIL", job.target, job.variant, job.ms))
    for _, p in ipairs(job.problems) do
      io.stdout:write("        ", p, "\n")
    end
  end
  io.stdout:write(("\n%d/%d passed in %.0f ms (cache %.0f ms)\n"):format(#r.jobs - r.failed, #r.jobs, r.total_ms, r.cache_ms))
  if r.failed > 0 then
    fail("run directory kept for debugging: " .. r.run_dir)
  elseif r.compat then
    io.stdout:write(r.compat, "\n")
  end
end

local command = arg[1]
local ok, err = pcall(function()
  if command == "print" then
    cmd_print(arg[2], arg[3], arg[4])
  elseif command == "generate" then
    cmd_generate(parse_opts({ unpack(arg, 2) }))
  elseif command == "verify" then
    cmd_verify({ unpack(arg, 2) })
  elseif command == "check" then
    cmd_check(parse_opts({ unpack(arg, 2) }))
  elseif command == nil or command == "help" or command == "-h" or command == "--help" then
    io.stdout:write(USAGE)
  else
    fail(("unknown command %q\n\n%s"):format(command, USAGE))
  end
end)
if not ok then
  fail(tostring(err))
end

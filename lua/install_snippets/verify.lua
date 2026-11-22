-- Verifies that every generated snippet installs and loads under the real,
-- pinned manager, in headless Neovim with isolated XDG directories.
--
-- No network on a warm run: a per-run gitconfig rewrites github.com URLs to a
-- local "remotes" dir holding cached mirrors (managers, dependencies) and a
-- throwaway git repo of the plugin under test. Snippets run unmodified.
--
-- Each target/variant job runs Neovim twice:
--   install  snippet + the manager's install step (errors are expected here,
--            e.g. vim-plug's setup block runs before PlugInstall)
--   clean    a fresh start; fire lazy triggers until setup runs, then assert

local readme = require("install_snippets.readme")
local snippets = require("install_snippets")
local version = require("install_snippets.version")

local M = {}

local TIMEOUT_MS = 60000

local function sh(cmd, opts)
  local r = vim.system(cmd, vim.tbl_extend("force", { text = true }, opts or {})):wait()
  if r.code ~= 0 then
    error(("command failed (%d): %s\n%s%s"):format(r.code, table.concat(cmd, " "), r.stdout or "", r.stderr or ""), 0)
  end
  return r
end

local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

local function q(s)
  return ("%q"):format(s)
end

-- Cache ---------------------------------------------------------------------

local function mirror(cache, repo, commit)
  local dir = ("%s/git/%s"):format(cache, repo)
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(vim.fs.dirname(dir), "p")
    sh({ "git", "clone", "-q", "--mirror", "https://github.com/" .. repo, dir })
  elseif commit and vim.system({ "git", "-C", dir, "cat-file", "-e", commit .. "^{commit}" }):wait().code ~= 0 then
    sh({ "git", "-C", dir, "fetch", "-q", "--tags", "origin" })
  end
  return dir
end

-- Remotes: <run>/remotes/<owner>/<name> and <name>.git both point at the repo.
local function add_remote(run, repo, dir)
  local base = ("%s/remotes/%s"):format(run, repo)
  vim.fn.mkdir(vim.fs.dirname(base), "p")
  vim.uv.fs_symlink(dir, base)
  vim.uv.fs_symlink(dir, base .. ".git")
end

-- A git repo of the plugin's current files, with the branches and tags the
-- spec asks for, so branch/version snippets have something to check out.
local function plugin_repo(run, plugin_dir, resolved)
  local dir = run .. "/plugin-src"
  vim.fn.mkdir(dir, "p")
  local ls = vim.system({ "git", "ls-files", "-co", "--exclude-standard" }, { cwd = plugin_dir, text = true }):wait()
  if ls.code == 0 and ls.stdout ~= "" then
    for _, file in ipairs(vim.split(ls.stdout, "\n", { trimempty = true })) do
      local dest = dir .. "/" .. file
      vim.fn.mkdir(vim.fs.dirname(dest), "p")
      vim.uv.fs_copyfile(plugin_dir .. "/" .. file, dest)
    end
  else
    sh({ "cp", "-R", plugin_dir .. "/.", dir })
    vim.fn.delete(dir .. "/.git", "rf")
  end
  local git = { "git", "-c", "user.name=verify", "-c", "user.email=verify@localhost", "-C", dir }
  local function g(...)
    sh(vim.list_extend(vim.list_slice(git), { ... }))
  end
  g("init", "-q", "-b", "main")
  g("add", "-A")
  g("commit", "-q", "-m", "snapshot")
  local seen = { main = true }
  for _, name in ipairs(resolved.names) do
    local v = resolved.variants[name]
    if v.branch and not seen[v.branch] then
      seen[v.branch] = true
      g("branch", v.branch)
    end
    if v.version then
      local tag = v.version
      if version.is_range(tag) then
        local range = vim.version.range(tag)
        tag = "v" .. tostring(range and range.from or "0.0.0")
      end
      if not seen["tag:" .. tag] then
        seen["tag:" .. tag] = true
        g("tag", tag)
      end
    end
  end
  return dir
end

-- Per-target harness ---------------------------------------------------------

-- Wraps require(main).setup as soon as the module is stored in
-- package.loaded, whichever loader produced it.
local PRELUDE = [[
_G.__verify = { setup_called = false, errors = {} }
local V, main = _G.__verify, @MAIN@
local function wrap(mod)
  if type(mod) ~= "table" or type(mod.setup) ~= "function" then
    return
  end
  local orig = mod.setup
  mod.setup = function(...)
    V.setup_called = true
    local r = { pcall(orig, ...) }
    if not r[1] then
      V.setup_error = tostring(r[2])
      error(r[2], 0)
    end
    return unpack(r, 2)
  end
end
-- require() first stores a placeholder (not a table) under the name; keeping it in a
-- side table leaves the key absent, so the real module still hits __newindex.
local pending = {}
setmetatable(package.loaded, {
  __index = function(_, k)
    return pending[k]
  end,
  __newindex = function(t, k, v)
    if k == main and type(v) ~= "table" then
      pending[k] = v
      return
    end
    pending[k] = nil
    if k == main then
      wrap(v)
    end
    rawset(t, k, v)
  end,
})
]]

local HARNESS = {}

HARNESS["lazy"] = {
  manager = "lazy",
  init = function(job)
    return table.concat({
      ("vim.opt.rtp:prepend(%s)"):format(q(job.manager_dir)),
      'require("lazy").setup({',
      "  spec = {",
      job.snippet,
      "  },",
      "  install = { missing = true, colorscheme = {} },",
      "  checker = { enabled = false },",
      "  change_detection = { enabled = false },",
      "  rocks = { enabled = false },",
      ("  lockfile = %s,"):format(q(job.dir .. "/lazy-lock.json")),
      "})",
    }, "\n")
  end,
}

HARNESS["vim.pack"] = {
  init = function(job)
    return job.snippet
  end,
}

HARNESS["vim-plug"] = {
  manager = "vim-plug",
  -- plug.vim lives at the repo root; it has to be found as autoload/plug.vim.
  init = function(job)
    write(job.dir .. "/snippet.vim", job.snippet)
    local rt = job.dir .. "/plug-rt"
    vim.fn.mkdir(rt .. "/autoload", "p")
    vim.uv.fs_symlink(job.manager_dir .. "/plug.vim", rt .. "/autoload/plug.vim")
    return table.concat({
      ("vim.opt.rtp:prepend(%s)"):format(q(rt)),
      ("vim.cmd.source(%s)"):format(q(job.dir .. "/snippet.vim")),
    }, "\n")
  end,
  install = 'vim.cmd("PlugInstall --sync")',
}

HARNESS["mini.deps"] = {
  manager = "mini.deps",
  init = function(job)
    return table.concat({
      ("vim.opt.rtp:prepend(%s)"):format(q(job.manager_dir)),
      'require("mini.deps").setup()',
      job.snippet,
    }, "\n")
  end,
  -- later() is a FIFO queue: once this runs, the snippet's later() has too.
  install = table.concat({
    "local done = false",
    "MiniDeps.later(function() done = true end)",
    "vim.wait(30000, function() return done end, 10)",
  }, "\n"),
}

-- Fires the spec's lazy triggers until setup has run, then records results.
local ASSERT = [[
local V, main, triggers, out = _G.__verify, @MAIN@, vim.json.decode(@TRIGGERS@), @OUT@
local function settle(ms)
  vim.wait(ms, function() return V.setup_called end, 5)
  return V.setup_called
end
local function try(desc, fn)
  local ok, err = pcall(fn)
  if not ok then
    V.errors[#V.errors + 1] = desc .. ": " .. tostring(err)
  end
end
local fired = {}
if not settle(100) then
  for _, t in ipairs(triggers) do
    fired[#fired + 1] = t.kind .. " " .. t.value
    if t.kind == "event" then
      local name, pattern = t.value:match("^(%S+)%s*(.*)$")
      if vim.fn.exists("##" .. name) == 0 then
        name, pattern = "User", name
      end
      try(fired[#fired], function()
        vim.api.nvim_exec_autocmds(name, { pattern = pattern ~= "" and pattern or nil })
      end)
    elseif t.kind == "ft" then
      try(fired[#fired], function()
        vim.cmd("enew")
        vim.bo.filetype = t.value
      end)
    elseif t.kind == "cmd" then
      try(fired[#fired], function()
        vim.cmd(t.value)
      end)
    elseif t.kind == "keys" then
      try(fired[#fired], function()
        vim.api.nvim_feedkeys(vim.keycode(t.value), "x", false)
      end)
    end
    if settle(500) then
      break
    end
  end
end
local ok, err = pcall(require, main)
local f = assert(io.open(out, "w"))
f:write(vim.json.encode({
  setup_called = V.setup_called,
  setup_error = V.setup_error,
  require_ok = ok,
  require_error = not ok and tostring(err) or nil,
  errors = V.errors,
  fired = fired,
}))
f:close()
vim.cmd("qa!")
]]

local function fill(template, vars)
  return (template:gsub("@(%u+)@", function(k)
    return assert(vars[k], k)
  end))
end

local function list(v)
  if v == nil then
    return {}
  end
  return type(v) == "table" and v or { v }
end

local function triggers(variant)
  local lazy, out = variant.lazy or {}, {}
  for _, kind in ipairs({ "event", "ft", "cmd", "keys" }) do
    for _, v in ipairs(list(lazy[kind])) do
      out[#out + 1] = { kind = kind, value = type(v) == "table" and v[1] or v }
    end
  end
  return out
end

-- Jobs -----------------------------------------------------------------------

local function error_lines(stderr)
  local lines = {}
  for line in (stderr or ""):gmatch("[^\n]+") do
    if line:find("Error") or line:find("E%d+:") or line:find("stack traceback") then
      lines[#lines + 1] = line
    end
  end
  return lines
end

local function job_env(job, run)
  return {
    HOME = job.dir .. "/home",
    PATH = os.getenv("PATH"),
    TMPDIR = os.getenv("TMPDIR") or "/tmp",
    XDG_CONFIG_HOME = job.dir .. "/config",
    XDG_DATA_HOME = job.dir .. "/data",
    XDG_STATE_HOME = job.dir .. "/state",
    XDG_CACHE_HOME = job.dir .. "/cache",
    GIT_CONFIG_GLOBAL = run .. "/gitconfig",
    GIT_CONFIG_NOSYSTEM = "1",
    GIT_TERMINAL_PROMPT = "0",
  }
end

local function start_job(job, run, nvim, on_done)
  local t0 = vim.uv.hrtime()
  local env = job_env(job, run)
  local function nv(extra, cb)
    local cmd = { nvim, "--headless", "-i", "NONE", "-u", job.dir .. "/init.lua" }
    vim.list_extend(cmd, extra)
    vim.system(cmd, { env = env, clear_env = true, cwd = job.dir, text = true, stdin = false, timeout = TIMEOUT_MS }, cb)
  end
  nv({ "-c", "luafile " .. job.dir .. "/install.lua", "-c", "qa!" }, function(install)
    nv({ "-c", "luafile " .. job.dir .. "/assert.lua" }, function(clean)
      job.ms = (vim.uv.hrtime() - t0) / 1e6
      job.install = install
      job.clean = clean
      on_done(job)
    end)
  end)
end

local function judge(job)
  local problems = {}
  local f = io.open(job.dir .. "/result.json")
  local r = f and vim.json.decode(f:read("*a"))
  if f then
    f:close()
  end
  if not r then
    problems[#problems + 1] = ("clean run produced no result (exit %s)"):format(tostring(job.clean.code))
    r = {}
  else
    if not r.require_ok then
      problems[#problems + 1] = "require failed: " .. tostring(r.require_error)
    end
    if not r.setup_called then
      problems[#problems + 1] = "setup() never ran"
        .. (#r.fired > 0 and (" (fired: " .. table.concat(r.fired, ", ") .. ")") or "")
    end
    if r.setup_error then
      problems[#problems + 1] = "setup() raised: " .. r.setup_error
    end
    for _, e in ipairs(r.errors or {}) do
      problems[#problems + 1] = e
    end
  end
  for _, line in ipairs(error_lines(job.clean.stderr)) do
    problems[#problems + 1] = "stderr: " .. line
  end
  job.result = r
  job.problems = problems
  job.ok = #problems == 0
  return job
end

-- Entry ----------------------------------------------------------------------

-- opts: spec, plugin (dir), cache (dir), lock (path), only (target), keep (bool)
function M.run(opts)
  local t0 = vim.uv.hrtime()
  local resolved = snippets.load(opts.spec)
  local lock = vim.json.decode(table.concat(vim.fn.readfile(opts.lock), "\n"))
  local nvim = os.getenv("NVIM_BIN") or vim.v.progpath
  local run = vim.fn.tempname() .. "-verify"
  vim.fn.mkdir(run, "p")

  -- Collect what the jobs need and fill the cache (network only when cold).
  local jobs, managers, deps = {}, {}, {}
  for _, name in ipairs(resolved.names) do
    local v = resolved.variants[name]
    for _, target in ipairs(v.targets) do
      if not opts.only or opts.only == target then
        jobs[#jobs + 1] = { target = target, variant = name, spec = v }
        local h = HARNESS[target]
        if h.manager then
          managers[h.manager] = lock[h.manager]
        end
        for _, dep in ipairs(v.dependencies or {}) do
          deps[dep] = true
        end
      end
    end
  end
  local t_cache = vim.uv.hrtime()
  for target, pin in pairs(managers) do
    managers[target] = { dir = mirror(opts.cache, pin.repo, pin.commit), commit = pin.commit }
  end
  for dep in pairs(deps) do
    add_remote(run, dep, mirror(opts.cache, dep))
  end
  add_remote(run, resolved.variants[resolved.names[1]].repo, plugin_repo(run, opts.plugin, resolved))
  write(
    run .. "/gitconfig",
    table.concat({
      ('[url "%s/remotes/"]'):format(run),
      "  insteadOf = https://github.com/",
      "  insteadOf = https://git::@github.com/",
      "  insteadOf = git@github.com:",
      "[advice]",
      "  detachedHead = false",
      "[init]",
      "  defaultBranch = main",
      "",
    }, "\n")
  )
  local cache_ms = (vim.uv.hrtime() - t_cache) / 1e6

  -- Write each job's files.
  for _, job in ipairs(jobs) do
    local h = HARNESS[job.target]
    job.dir = ("%s/jobs/%s-%s"):format(run, job.target, job.variant)
    vim.fn.mkdir(job.dir .. "/home", "p")
    job.snippet = snippets.render(job.target, job.spec)
    if h.manager then
      local m = managers[h.manager]
      job.manager_dir = job.dir .. "/manager"
      sh({ "git", "clone", "-q", "--shared", "--no-checkout", m.dir, job.manager_dir })
      sh({ "git", "-C", job.manager_dir, "checkout", "-q", m.commit })
    end
    write(job.dir .. "/init.lua", fill(PRELUDE, { MAIN = q(job.spec.main) }) .. "\n" .. h.init(job) .. "\n")
    write(job.dir .. "/install.lua", (h.install or "") .. "\n")
    write(
      job.dir .. "/assert.lua",
      fill(ASSERT, {
        MAIN = q(job.spec.main),
        TRIGGERS = q(vim.json.encode(triggers(job.spec))),
        OUT = q(job.dir .. "/result.json"),
      })
    )
  end

  -- Run every job in parallel.
  local pending = #jobs
  for _, job in ipairs(jobs) do
    start_job(job, run, nvim, function()
      pending = pending - 1
    end)
  end
  vim.wait(TIMEOUT_MS * 2 + 5000, function()
    return pending == 0
  end, 10)

  local failed = 0
  for _, job in ipairs(jobs) do
    judge(job)
    if not job.ok then
      failed = failed + 1
    end
  end
  if failed == 0 and not opts.keep then
    vim.fn.delete(run, "rf")
  end
  return {
    jobs = jobs,
    failed = failed,
    run_dir = run,
    cache_ms = cache_ms,
    total_ms = (vim.uv.hrtime() - t0) / 1e6,
    compat = readme.compat_line(lock, (function()
      local seen, out = {}, {}
      for _, job in ipairs(jobs) do
        if not seen[job.target] then
          seen[job.target] = true
          out[#out + 1] = job.target
        end
      end
      return out
    end)(), (function()
      local titles = {}
      for name, t in pairs(snippets.targets) do
        titles[name] = t.title
      end
      return titles
    end)()),
  }
end

return M

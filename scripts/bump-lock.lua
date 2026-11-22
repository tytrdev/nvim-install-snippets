-- Updates managers.lock to the latest release tag of each manager and of
-- Neovim. Run with `nvim --clean -l scripts/bump-lock.lua`. Prints what
-- changed and exits 0 either way; the nightly job diffs the file.

local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/scripts/bump%-lock%.lua$") or "."
local path = root .. "/managers.lock"
local lock = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))

-- Highest stable semver tag and its commit (peeled for annotated tags).
local function latest(repo)
  local r = vim.system({ "git", "ls-remote", "--tags", "https://github.com/" .. repo }, { text = true }):wait()
  assert(r.code == 0, ("ls-remote %s failed: %s"):format(repo, r.stderr))
  local best, best_v, commits = nil, nil, {}
  for sha, ref in r.stdout:gmatch("(%x+)\trefs/tags/([^\n]+)") do
    local tag, peeled = ref:gsub("%^{}$", "")
    if peeled > 0 or not commits[tag] then
      commits[tag] = sha
    end
    local v = tag:match("^v?%d+%.%d+%.%d+$") and vim.version.parse(tag)
    if v and (not best_v or v > best_v) then
      best, best_v = tag, v
    end
  end
  return best, commits[best]
end

local changes = {}
local nvim_tag = latest("neovim/neovim")
if nvim_tag ~= lock.neovim.version then
  changes[#changes + 1] = ("neovim %s -> %s"):format(lock.neovim.version, nvim_tag)
  lock.neovim.version = nvim_tag
end
local names = vim.tbl_keys(lock)
table.sort(names)
for _, name in ipairs(names) do
  local pin = lock[name]
  if pin.repo then
    local tag, commit = latest(pin.repo)
    if tag ~= pin.version or commit ~= pin.commit then
      changes[#changes + 1] = ("%s %s -> %s"):format(name, pin.version, tag)
      pin.version, pin.commit = tag, commit
    end
  end
end

-- Same layout as the hand-written file: one entry per line, fixed order.
local order = { "neovim", "lazy", "vim-plug", "mini.deps" }
local lines = { "{" }
for i, name in ipairs(order) do
  local pin = lock[name]
  local fields = {}
  for _, k in ipairs({ "repo", "version", "commit" }) do
    if pin[k] then
      fields[#fields + 1] = ('"%s": "%s"'):format(k, pin[k])
    end
  end
  lines[#lines + 1] = ('  "%s": { %s }%s'):format(name, table.concat(fields, ", "), i < #order and "," or "")
end
lines[#lines + 1] = "}"
vim.fn.writefile(lines, path)

io.stdout:write(#changes == 0 and "managers.lock is current\n" or (table.concat(changes, "\n") .. "\n"))

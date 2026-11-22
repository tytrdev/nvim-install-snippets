-- Tiny plugin used to self-test generated snippets. setup() records that it
-- ran and with which options, so verification can assert on it.
local M = {}

M.did_setup = false
M.opts = nil

function M.setup(opts)
  M.did_setup = true
  M.opts = opts or {}
  vim.g.fixture_setup_ran = true
  vim.api.nvim_create_user_command("FixtureRun", function()
    vim.g.fixture_ran = true
  end, { force = true })
end

return M

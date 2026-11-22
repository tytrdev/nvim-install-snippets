{
  "example/fixture.nvim",
  branch = "main",
  dependencies = { "nvim-lua/plenary.nvim" },
  build = "touch build.stamp",
  event = "VeryLazy",
  cmd = { "FixtureRun" },
  ft = { "lua" },
  keys = {
    { "<leader>F", "<cmd>FixtureRun<cr>", desc = "Run fixture" },
  },
  opts = {
    enabled = true,
    filetypes = { "lua", "vim" },
    greeting = "hello",
    level = 2,
    ui = {
      border = "rounded",
      width = 0.5,
    },
  },
  config = function(_, opts)
    require("fixture").setup(opts)
    vim.g.fixture_config_ran = true
  end,
}

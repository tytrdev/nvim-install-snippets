{
  "example/fixture.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  build = "touch build.stamp",
  event = "VeryLazy",
  cmd = { "FixtureRun" },
  ft = { "lua" },
  keys = {
    { "<leader>F", "<cmd>FixtureRun<cr>", desc = "Run fixture" },
  },
  opts = {},
}

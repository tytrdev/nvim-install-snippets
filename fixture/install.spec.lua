return {
  repo = "example/fixture.nvim",
  dependencies = { "nvim-lua/plenary.nvim" },
  build = "touch build.stamp",
  lazy = {
    event = "VeryLazy",
    cmd = { "FixtureRun" },
    ft = { "lua" },
    keys = {
      { "<leader>F", "<cmd>FixtureRun<cr>", desc = "Run fixture" },
    },
  },
  variants = {
    minimal = { opts = {} },
    full = {
      branch = "main",
      opts = {
        enabled = true,
        greeting = "hello",
        level = 2,
        filetypes = { "lua", "vim" },
        ui = { border = "rounded", width = 0.5 },
      },
      config = [[
        vim.g.fixture_config_ran = true
      ]],
    },
  },
}

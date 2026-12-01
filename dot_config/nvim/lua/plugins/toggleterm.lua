return {
    "akinsho/toggleterm.nvim",
    version = "*",
    keys = {
        { "<A-t>", "<Cmd>ToggleTerm<CR>", mode = { "n", "t" }, desc = "切换悬浮终端" },
    },
    config = true,
    opts = {
        direction = "float",
        shell = vim.o.shell,
        float_opts = {
            border = "curved",
            width = function() return math.max(1, math.floor(vim.o.columns * 0.86)) end,
            height = function() return math.max(1, math.floor(vim.o.lines * 0.76)) end,
            winblend = 0,
        },
    },
}

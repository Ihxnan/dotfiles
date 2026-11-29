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
    },
}

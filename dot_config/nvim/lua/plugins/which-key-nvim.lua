return {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
        win = { border = "rounded", padding = { 1, 2 } },
        spec = {
            { "<leader>a", group = "AI / Codex" },
            { "<leader>j", group = "Notebook", icon = "" },
            { "<leader>r", group = "Python run / test" },
            { "<leader>h", group = "Git changes", icon = "" },
            { "<leader>w", group = "Windows" },
            { "<leader>d", group = "Diagnostics" },
        },
    },
    keys = {
        {
            "<leader>?",
            function()
                require("which-key").show({ global = false })
            end,
            desc = "Buffer Local Keymaps (which-key)",
        },
    },
}

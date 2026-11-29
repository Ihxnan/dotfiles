return {
    {
        "nvim-telescope/telescope.nvim",
        dependencies = { "nvim-lua/plenary.nvim" },
        cmd = "Telescope",
        keys = {
            { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "查找文件" },
            { "<leader>fg", "<cmd>Telescope live_grep<cr>", desc = "全文搜索（需要 rg）" },
            { "<leader>fb", "<cmd>Telescope buffers<cr>", desc = "查找缓冲区" },
            { "<leader>fh", "<cmd>Telescope help_tags<cr>", desc = "搜索帮助" },
            { "<leader>fr", "<cmd>Telescope oldfiles<cr>", desc = "最近文件" },
        },
        -- 配置函数，在插件加载后执行
        config = function()
            require("telescope").setup({})

            -- 搜索界面透明背景
            vim.api.nvim_set_hl(0, "TelescopeNormal",       { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopeBorder",       { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopePromptNormal", { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopePromptBorder", { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopeResultsNormal", { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopeResultsBorder", { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopePreviewNormal", { bg = "none" })
            vim.api.nvim_set_hl(0, "TelescopePreviewBorder", { bg = "none" })
        end,
    },
}

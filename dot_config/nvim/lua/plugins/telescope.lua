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
            require("telescope").setup({
                defaults = {
                    prompt_prefix = "   ", selection_caret = "▎ ",
                    sorting_strategy = "ascending",
                    layout_strategy = "horizontal",
                    layout_config = {
                        width = 0.88, height = 0.82,
                        horizontal = { prompt_position = "top", preview_width = 0.52, preview_cutoff = 110 },
                    },
                    borderchars = { "─", "│", "─", "│", "╭", "╮", "╯", "╰" },
                    -- "smart" compares each path with every previously seen
                    -- path and retains that history across pickers. Truncate
                    -- only the displayed path, keeping matching unchanged.
                    path_display = { "truncate" },
                },
            })
        end,
    },
}

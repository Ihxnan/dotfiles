return {
    "akinsho/bufferline.nvim",
    version = "*",                     -- 使用最新稳定版，也可指定具体版本如 "v3.6.0"
    dependencies = {
        "nvim-tree/nvim-web-devicons", -- bufferline 依赖图标，可选
    },
    event = "VeryLazy",                -- 懒加载时机，VeryLazy 表示 Neovim 启动完成后加载
    config = function()
        -- Bufferline 4.9.1 still calls vim.F.if_nil when applying highlights.
        -- Scope the alias to this function, including later colorscheme changes.
        local set = require("bufferline.highlights").set
        local env = getfenv(set)
        local helpers = setmetatable({ if_nil = vim.nonnil }, { __index = vim.F })
        local api = setmetatable({ F = helpers }, { __index = vim })
        setfenv(set, setmetatable({ vim = api }, { __index = env }))
        require("bufferline").setup({
            options = {
                always_show_bufferline = false,
                indicator = { style = "none" },
                diagnostics = "nvim_lsp",
                offsets = {
                    {
                        filetype = "neo-tree",
                        text = "File Explorer",
                        highlight = "Directory",
                        text_align = "left",
                    },
                },
            },
        })
    end,
}

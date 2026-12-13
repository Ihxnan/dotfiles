return {
    {
        "folke/noice.nvim",
        event = "VeryLazy",
        dependencies = { "rcarriga/nvim-notify", "MunifTanjim/nui.nvim" },
        opts = {
            lsp = {
                signature = { enabled = true, auto_open = { enabled = false } },
                override = {
                    ["vim.lsp.util.convert_input_to_markdown_lines"] = true,
                    ["vim.lsp.util.stylize_markdown"] = true,
                },
            },
            cmdline = {
                enabled = true,
                view = "cmdline_popup",
                format = {
                    cmdline = { pattern = "^:", icon = "", lang = "vim" },
                    search_down = { kind = "search", pattern = "^/", icon = " ", lang = "regex" },
                    search_up = { kind = "search", pattern = "^%?", icon = " ", lang = "regex" },
                    filter = { pattern = "^:%s*!", icon = "$", lang = "bash" },
                    lua = { pattern = "^:%s*lua%s+", icon = "", lang = "lua" },
                    help = { pattern = "^:%s*h%s+", icon = "" },
                },
            },
            -- Noice 负责显示补全菜单；补全内容由 Neovim/Blink 提供。
            popupmenu = { enabled = true, backend = "nui" },
            views = {
                cmdline_popup = {
                    position = { row = "50%", col = "50%" },
                    -- Scale with the editor width so narrow terminals do not clip the popup.
                    size = { width = "70%", min_width = 1, height = "auto" },
                },
                popupmenu = {
                    relative = "editor",
                    position = { row = 8, col = "50%" },
                    size = { width = "70%", min_width = 1, height = 10 },
                    border = { style = "rounded", padding = { 0, 1 } },
                    win_options = { winhighlight = { Normal = "Normal", FloatBorder = "DiagnosticInfo" } },
                },
            },
            messages = { enabled = true, view = "notify", view_error = "notify" },
            commands = { history = { view = "split" } },
        },
        config = function(_, opts)
            require("notify").setup({
                background_colour = "#000000",
                max_width = 50,
                max_height = 20,
                top_down = false,
            })
            require("noice").setup(opts)
            vim.opt.wildmode = "longest:full,full"
            vim.opt.wildignorecase = true
        end,
    },
}

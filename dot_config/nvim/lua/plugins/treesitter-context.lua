return {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufNewFile" },
    opts = {
        max_lines = 3,
        min_window_height = 20,
        multiline_threshold = 1,
        trim_scope = "outer",
        mode = "cursor",
        separator = nil,
        on_attach = function(buf)
            return vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "alpha"
        end,
    },
}

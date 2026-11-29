return {
    "dhruvasagar/vim-table-mode",
    ft = { "markdown", "text" },
    config = function()
        vim.g.table_mode_corner = "|"
        local function enable()
            vim.cmd("TableModeEnable")
        end
        vim.api.nvim_create_autocmd("FileType", {
            group = vim.api.nvim_create_augroup("ConfigTableMode", { clear = true }),
            pattern = { "markdown", "text" },
            callback = enable,
        })
        -- lazy.nvim 首次加载时当前缓冲区的 FileType 可能已经触发。
        vim.schedule(function()
            if vim.bo.filetype == "markdown" or vim.bo.filetype == "text" then
                enable()
            end
        end)
    end,
}

return {
    "wsdjeg/vim-fetch",
    init = function()
        vim.keymap.set("n", "<leader><CR>", "gF", { desc = "打开文件并跳转行列" })
    end,
}

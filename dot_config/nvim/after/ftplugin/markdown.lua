vim.opt_local.spelllang = { "en_us", "cjk" }
vim.opt_local.spell = true

vim.keymap.set("n", "<leader>[", "[s", { buffer = true, desc = "上一个拼写问题" })
vim.keymap.set("n", "<leader>]", "]s", { buffer = true, desc = "下一个拼写问题" })
vim.keymap.set("n", "<leader>=", "z=", { buffer = true, desc = "查看拼写建议" })

vim.b.undo_ftplugin = (vim.b.undo_ftplugin or "") .. "|setlocal spell< spelllang<"
    .. "|silent! nunmap <buffer> <leader>[|silent! nunmap <buffer> <leader>]"
    .. "|silent! nunmap <buffer> <leader>="

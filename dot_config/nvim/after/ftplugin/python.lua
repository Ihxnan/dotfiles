vim.opt_local.tabstop = 4
vim.opt_local.shiftwidth = 4
vim.opt_local.softtabstop = 4
vim.opt_local.expandtab = true

local function terminal(argv)
    vim.cmd("write")
    vim.cmd("split")
    vim.fn.jobstart(argv, { term = true })
    vim.cmd("startinsert")
end

local opts = { buffer = true, silent = true }
vim.keymap.set("n", "<leader>rr", function()
    local src = vim.api.nvim_buf_get_name(0)
    terminal({ vim.fn.exepath("python3"), src })
end, vim.tbl_extend("force", opts, { desc = "Python: 运行当前文件" }))
vim.keymap.set("n", "<leader>rt", function()
    local src = vim.api.nvim_buf_get_name(0)
    terminal({ vim.fn.exepath("python3"), "-m", "pytest", src, "-x", "--tb=short" })
end, vim.tbl_extend("force", opts, { desc = "Python: 运行当前测试文件" }))
vim.keymap.set("n", "<leader>rT", function()
    terminal({ vim.fn.exepath("python3"), "-m", "pytest", "-x", "--tb=short" })
end, vim.tbl_extend("force", opts, { desc = "Python: 运行全部测试" }))

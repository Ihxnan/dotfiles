vim.opt_local.indentexpr = ""   -- 禁用 Treesitter 缩进
vim.opt_local.cindent = true    -- 启用 C 风格缩进
-- 与原先 FileType 回调中实际生效的设置一致：独立大括号与控制语句对齐。
vim.opt_local.cinoptions = "{0,m1,s1,C1,g0,w1,}0,:0,l1,N-s,t0,(0"
vim.opt_local.shiftwidth = 4    -- 缩进 4 空格
vim.opt_local.tabstop = 4       -- Tab 显示为 4 空格
vim.opt_local.expandtab = true  -- 用空格代替 Tab

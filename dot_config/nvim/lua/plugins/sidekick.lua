local function send(message)
    require("sidekick.cli").send({ name = "codex", msg = message, submit = false, focus = true })
end

return {
    "folke/sidekick.nvim",
    cmd = "Sidekick",
    dependencies = { "folke/snacks.nvim", "nvim-telescope/telescope.nvim" },
    keys = {
        { "<leader>ai", function()
            if vim.bo.buftype == "" and vim.bo.modified then
                local ok, err = pcall(vim.cmd.update)
                if not ok then
                    vim.notify("保存当前文件失败：" .. tostring(err), vim.log.levels.ERROR)
                    return
                end
            end
            require("sidekick.cli").toggle({ name = "codex", focus = true })
        end, desc = "AI: 保存当前文件并切换 Codex 侧栏" },
        { "<leader>af", function() send("{file}") end, desc = "AI: 发送当前文件" },
        { "<leader>as", function() send("代码位置：{position}\n选中代码：\n{selection}") end,
            mode = "x", desc = "AI: 发送选区及文件位置" },
        { "<leader>ad", function() send("请分析这些诊断并提出修复建议：\n{file}\n{diagnostics}") end,
            desc = "AI: 分析当前文件诊断" },
        { "<leader>ap", function()
            require("sidekick.cli").prompt({ cb = function(_, context)
                if context then
                    require("sidekick.cli").send({ name = "codex", text = context, submit = false, focus = true })
                end
            end })
        end, mode = { "n", "x" }, desc = "AI: 选择提示词" },
        { "<leader>ah", function() require("sidekick.cli").hide({ name = "codex" }) end,
            desc = "AI: 隐藏 Codex（保留进程）" },
    },
    opts = {
        nes = { enabled = false },
        copilot = { status = { enabled = false } },
        cli = {
            mux = { enabled = false },
            picker = "telescope",
            win = {
                layout = "right",
                config = function(terminal)
                    terminal.opts.split.width = require("config.sidekick_ui").width()
                end,
                wo = {
                    winhighlight = "Normal:CodexPanel,NormalNC:CodexPanel,EndOfBuffer:CodexPanel,SignColumn:CodexPanel,WinSeparator:CodexBorder,WinBar:CodexPanel,WinBarNC:CodexPanel",
                },
            },
            prompts = {
                explain = "请用中文解释 {this}，包括关键逻辑与边界条件。",
                review = "请审查 {file}，优先指出实际错误、边界条件和性能问题。",
                optimize = "请分析 {this} 的时间、空间复杂度，提出优化建议。",
                diagnostics = "请分析当前文件的诊断并提出修复建议：\n{file}\n{diagnostics}",
            },
        },
    },
    config = function(_, opts)
        require("config.sidekick_ui").setup()
        require("sidekick").setup(opts)
    end,
}

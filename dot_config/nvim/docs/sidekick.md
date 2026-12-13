# Sidekick / Codex 试用

复用本机 `codex` 命令和登录，首次未登录时先在终端运行 `codex login`。
插件按命令或快捷键加载。关闭了 Copilot NES，不需要 Copilot 订阅或 ACP 适配器。

| 快捷键 | 功能 |
| --- | --- |
| `<leader>ai` | 保存当前已修改的文件，再打开或隐藏 Codex 右侧栏。 |
| `<leader>af` | 发送当前文件引用 |
| `<leader>as` | 可视模式下发送文件名、行列范围及选中代码 |
| `<leader>ad` | 发送当前文件诊断，分析修复建议 |
| `<leader>ap` | 选择提示词，支持解释、审查、优化等 |
| `<leader>ah` | 隐藏侧栏，保留进程 |

`<leader>` 是空格，`a` 是小写。内容放入 Codex 输入框后，按回车提交。
如果当前文件保存失败，`<leader>ai` 会提示错误并取消侧栏切换。终端等特殊缓冲区会直接切换侧栏。
文件引用需要文件已保存到磁盘；选区可直接发送。全局 `Tab` 格式化保持原样。
侧栏中 `Ctrl+Q` 进入普通模式，随后 `q` 隐藏侧栏；`Ctrl+H` 返回左侧代码窗口。
`Ctrl+C` 可中断 Codex 正在执行的任务。退出 Neovim 后，可使用 Codex 的 resume 功能恢复对话；
此试用未启用 tmux/zellij 进程保活。

Sidekick 会监听 AI 对磁盘文件的修改，通知 Neovim 检查文件变更。
模型、权限和执行设置由 Codex 管理。

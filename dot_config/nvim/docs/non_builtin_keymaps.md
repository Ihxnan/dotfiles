# 自定义与插件快捷键

本文只列出本配置添加、改写或由插件提供的快捷键，不列 Neovim 原生操作。&lt;leader&gt; 是空格，&lt;localleader&gt; 是反斜杠。模式：普通=普通模式，插入=插入模式，选择=视觉选择模式，终端=终端模式。标注“文件局部”的映射仅在相应类型的缓冲区可用。

## 全局编辑

| 快捷键                | 模式                 | 功能                  | 说明                                       |
| --------------------- | -------------------- | --------------------- | ------------------------------------------ |
| jk                    | 插入、终端           | 退出当前模式          | 插入模式回普通模式；终端模式回终端普通模式 |
| Ctrl+S                | 插入                 | 保存文件              | 先退出插入模式再写入                       |
| Ctrl+Shift+S          | 普通                 | 保存文件              | 终端需能区分 Ctrl+Shift+S                  |
| Ctrl+C                | 普通                 | 复制当前行            | 写入系统剪贴板                             |
| Ctrl+C                | 选择                 | 复制选区              | 写入系统剪贴板                             |
| Ctrl+X                | 普通                 | 剪切当前行            | 写入系统剪贴板                             |
| Ctrl+V                | 普通                 | 粘贴系统剪贴板        | 在光标前粘贴                               |
| Ctrl+A 后 Ctrl+C      | 普通                 | 复制整个文件          | 写入系统剪贴板                             |
| Ctrl+A 后 Ctrl+X      | 普通                 | 剪切整个文件          | 写入系统剪贴板                             |
| Ctrl+A 后 Ctrl+V      | 普通                 | 用剪贴板覆盖整个文件  | 先全选，再替换全文                         |
| Ctrl+A 后 Ctrl+I      | 普通                 | 展开并复制竞赛模板    | 需要安装 ihxnan 模板/头文件                |
| j / k                 | 普通                 | 按屏幕显示行移动      | 覆盖原生按逻辑行移动的行为                 |
| J / K                 | 普通                 | 快速上下移动 5 行     | 覆盖原生 J/K 行操作                        |
| J / K                 | 选择                 | 上下移动选中行        | 移动后保留选择                             |
| ii                    | 选择                 | 退出选择模式          |                                            |
| n / N                 | 普通                 | 下一个/上一个搜索结果 | 同时将结果居中显示                         |
| &lt;leader&gt;nh      | 普通                 | 清除搜索高亮          |                                            |
| &lt;leader&gt;q       | 普通                 | 关闭当前窗口          | 映射为 :q；最后一个窗口关闭时退出 Neovim   |
| Tab | 普通 | 格式化当前文件 | Conform 按文件类型选择格式化器 |
| s                     | 普通、选择、操作待决 | Flash 跳转            | 输入屏幕提示的标签完成跳转                 |

## 窗口与缓冲区

| 快捷键                            | 模式             | 功能                          | 说明                          |
| --------------------------------- | ---------------- | ----------------------------- | ----------------------------- |
| Ctrl+H/J/K/L                      | 普通、插入、终端 | 切换到相邻窗口                | 插入/终端模式会先转入普通模式 |
| &lt;leader&gt;wv                  | 普通             | 水平分割窗口                  | 新窗口在下方                  |
| &lt;leader&gt;wh                  | 普通             | 垂直分割窗口                  | 新窗口在右侧                  |
| gwh/gwj/gwk/gwl                   | 普通             | 将当前窗口移至左/下/上/右侧   |                               |
| gwd                               | 普通             | 关闭当前窗口                  |                               |
| gwo                               | 普通             | 只保留当前窗口                | 关闭其他窗口                  |
| Alt+= / Alt+-                     | 普通             | 增大/减小窗口宽度             | Alt 组合是否可用取决于终端    |
| H / L                             | 普通             | 保存并切换前/后一个缓冲区     | Bufferline                    |
| gbh / gbl                         | 普通             | 切换前/后一个缓冲区           |                               |
| gbd                               | 普通             | 关闭当前缓冲区                |                               |
| gbo                               | 普通             | 关闭其他缓冲区                | Bufferline                    |
| &lt;leader&gt;e                   | 普通             | 开关 Neo-tree 文件树          |                               |
| Alt+T                             | 普通、终端       | 开关浮动终端                  | ToggleTerm                    |
| Ctrl+G                            | 普通             | 新标签页打开 lazygit          | 需要安装 lazygit 与 fish      |
| &lt;leader&gt;t / &lt;leader&gt;s | 普通             | 保存并打开垂直/水平 fish 终端 |                               |
| F6                                | 普通             | 在 VS Code 打开当前目录       | 需要 code 命令                |
| &lt;leader&gt;?                   | 普通             | 显示当前缓冲区快捷键帮助      | Which-key                     |

## 查找与导航

| 快捷键                   | 模式 | 功能                         | 说明                                      |
| ------------------------ | ---- | ---------------------------- | ----------------------------------------- |
| &lt;leader&gt;ff         | 普通 | 查找文件                     | Telescope；搜索当前工作目录               |
| &lt;leader&gt;fg         | 普通 | 全文搜索                     | Telescope live grep；需要 rg              |
| &lt;leader&gt;fb         | 普通 | 查找已打开缓冲区             | Telescope                                 |
| &lt;leader&gt;fh         | 普通 | 搜索帮助文档                 | Telescope                                 |
| &lt;leader&gt;fr         | 普通 | 打开最近文件                 | Telescope                                 |
| &lt;leader&gt;&lt;CR&gt; | 普通 | 打开光标下文件并跳到指定位置 | vim-fetch；支持的 file:line[:column] 文本 |

## C、C++ 与竞赛

| 快捷键          | 模式 | 功能                             | 说明                                                |
| --------------- | ---- | -------------------------------- | --------------------------------------------------- |
| ru              | 普通 | 编译并运行当前 C/C++/CUDA 文件   | CUDA 用 nvcc；C/C++ 使用配置的 GNU 工具链           |
| rk              | 普通 | 编译并启动 GDB                   | 带 -g -O0 -DIHXNAN；需要 GDB                        |
| rc              | 普通 | 运行 Companion 样例并判题        | 不加 -DIHXNAN；使用 .N.out 对拍                     |
| rd              | 普通 | 带本地宏运行并判题               | 加 -DIHXNAN；需要样例输入文件                       |
| rl              | 普通 | 使用本地宏交互运行               | 加 -DIHXNAN，读取标准输入                           |
| rn              | 普通 | 用当前源码对应的 .txt 输入运行   | 加 -DIHXNAN                                         |
| rp              | 普通 | 粘贴剪贴板到 .txt 后运行         | 写入成功后启动；加 -DIHXNAN                         |
| cd              | 普通 | 打开当前源码对应的 .txt 数据文件 | 自动创建父目录                                      |
| cp              | 普通 | 用剪贴板覆盖当前 .txt 数据文件   |                                                     |
| ct              | 普通 | 打开算法模板目录                 | ~/Github/Template                                   |
| dp              | 普通 | 保存并运行 dp 工具               | 需要个人 dp 命令                                    |
| &lt;leader&gt;p | 普通 | 提交当前文件到个人服务器         | 调用 ~/.local/bin/server push；需配置并可访问服务器 |
| gmp / gmc       | 普通 | 启动/关闭 HTML 实时预览          | 仅支持 HTML 缓冲区；LivePreview                     |

## Python 与 Notebook

以下映射在 Python 缓冲区生效，包括 Jupytext 打开的 .ipynb。Notebook 单元格映射须在启动内核并等待 ready 后使用。

| 快捷键                              | 模式       | 功能                        | 说明                             |
| ----------------------------------- | ---------- | --------------------------- | -------------------------------- |
| &lt;leader&gt;rr                    | 普通       | 运行当前 Python 文件        | 分屏终端执行 python3             |
| &lt;leader&gt;rt                    | 普通       | 用 pytest 测试当前文件      | -x --tb=short                    |
| &lt;leader&gt;rT                    | 普通       | 在当前目录运行全部 pytest   | -x --tb=short                    |
| &lt;leader&gt;ji                    | 普通       | 检测项目虚拟环境，选择并启动内核 | Notebook / Molten                |
| &lt;leader&gt;jr                    | 普通、选择 | 执行当前单元格/选区         | 按 # %% 单元格范围执行           |
| &lt;leader&gt;ja                    | 普通       | 从文件开头执行到当前单元格  | 包含当前格；跳过 Markdown 和空格 |
| &lt;leader&gt;jA                    | 普通       | 按顺序执行所有代码单元格    | 需先启动内核                     |
| &lt;leader&gt;jl                    | 普通       | 执行当前行                  |                                  |
| &lt;leader&gt;jn / &lt;leader&gt;jp | 普通       | 跳到下一格/上一格           |                                  |
| &lt;leader&gt;jo / &lt;leader&gt;jh | 普通       | 显示/隐藏输出               |                                  |
| &lt;leader&gt;je                    | 普通       | 进入输出窗口                |                                  |
| &lt;leader&gt;js                    | 普通       | 保存代码和本次输出到 .ipynb | 先写入代码，再导出 Molten 输出   |
| &lt;leader&gt;ju                    | 普通       | 从 .ipynb 导入已保存输出    | 需要运行中的内核                 |
| &lt;leader&gt;jx / &lt;leader&gt;jk | 普通       | 中断执行/重启内核           |                                  |

Notebook 相关命令：NotebookNew path/to/file.ipynb 新建 Notebook；NotebookPython /path/to/python 指定当前缓冲区的 Pyright 解释器。

## 补全菜单

以下快捷键在 Blink 补全菜单或文档窗口打开时使用，通常处于插入模式。

| 快捷键          | 功能                        | 说明                       |
| --------------- | --------------------------- | -------------------------- |
| Ctrl+O          | 显示补全菜单/文档           | 重新按可隐藏文档           |
| Ctrl+E          | 关闭补全菜单                |                            |
| Ctrl+Y          | 接受当前补全项              |                            |
| Ctrl+N / Ctrl+P | 下一个/上一个候选项         | 没有菜单时回退给其他映射   |
| Ctrl+B / Ctrl+F | 向上/向下滚动文档           |                            |
| Tab / Shift+Tab | 下一个/上一个代码片段占位符 | 无可跳转片段时回退默认行为 |

## 其他插件

| 快捷键          | 模式                 | 功能                     | 插件/条件  |
| --------------- | -------------------- | ------------------------ | ---------- |
| s               | 普通、选择、操作待决 | 标签式快速跳转           | Flash      |
| &lt;A-t&gt;     | 普通、终端           | 开关浮动终端             | ToggleTerm |
| &lt;leader&gt;? | 普通                 | 显示当前缓冲区快捷键帮助 | Which-key  |

&lt;leader&gt; 是空格，所以例如 &lt;leader&gt;ff 表示依次按空格、f、f。大写字母需按 Shift；&lt;C-a&gt;&lt;C-i&gt; 表示先按 Ctrl+A，再按 Ctrl+I。

## LSP、诊断与调试

| 快捷键                              | 模式 | 功能                         | 说明                                      |
| ----------------------------------- | ---- | ---------------------------- | ----------------------------------------- |
| gh                                  | 普通 | 查看 LSP 悬浮文档            |                                           |
| &lt;leader&gt;rn                    | 普通 | 重命名符号                   | LSP                                       |
| &lt;leader&gt;ca                    | 普通 | 执行代码动作                 | LSP                                       |
| &lt;leader&gt;] / &lt;leader&gt;[   | 普通 | 下一个/上一个诊断            | LSP 缓冲区，浮窗显示详情                  |
| &lt;leader&gt;] / &lt;leader&gt;[   | 普通 | 下一个/上一个拼写问题        | Markdown                                  |
| &lt;leader&gt;=                    | 普通 | 查看光标处单词的拼写建议    | Markdown                                  |
| &lt;leader&gt;dh / &lt;leader&gt;dl | 普通 | 打开诊断浮窗/位置列表        |                                           |
| &lt;leader&gt;uh                    | 普通 | 切换参数与类型提示           | 当前缓冲区；LSP 支持时可用，默认自动开启  |
| &lt;leader&gt;ul                    | 普通 | 选择诊断语言                 | Pyright 简体中文/英文；选择后重启 Pyright |
| ]c / [c                             | 普通 | 下一个/上一个 Git hunk       | Gitsigns                                  |
| &lt;leader&gt;hs / &lt;leader&gt;hr | 普通 | 暂存/撤销当前 hunk           | Gitsigns                                  |
| &lt;leader&gt;hp                    | 普通 | 预览当前 hunk                | Gitsigns                                  |
| &lt;leader&gt;hS / &lt;leader&gt;hu | 普通 | 暂存整个缓冲区/撤销暂存 hunk | Gitsigns                                  |
| &lt;leader&gt;gb                    | 普通 | 查看当前行 Git blame         | Gitsigns                                  |

`:Alpha` 打开首页；`:CompanionStatus`、`:CompanionStart`、`:CompanionStop` 管理 Competitive Companion 接收器。浏览器扩展的收题操作不绑定 Neovim 按键。

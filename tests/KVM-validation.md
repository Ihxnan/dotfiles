# KVM 验证记录

日期：2026-12-09。测试对象为本地未提交工作区，不代表 GitHub 当前提交。

## 环境

- 独立测试虚拟机 `chezmoi-arch-e2e-20261209`，UEFI、4 vCPU、4 GiB RAM、45 GiB virtio 磁盘。
- ISO：`/ISO/archlinux-2026.12.01-x86_64.iso`。
- ISO 中运行 `archinstall.sh`，使用 root 所有且权限 600 的答案文件、显式 `--erase-disk /dev/vda`、`--no-reboot --skip-reflector`。镜像测速步骤未在本次实装中运行。
- 基础安装后临时添加 SSH 与自动登录用于自动化检查，均不属于安装脚本的预装内容。
- 将工作区打包为虚拟机内的临时 Git 来源，普通用户执行 `chezmoi init /tmp/chezmoi-origin --apply`；关机中断后用 `chezmoi apply` 继续。未执行发布后的 GitHub URL 验证。

## 通过

- 基础安装完成，磁盘 Btrfs 根目录、home 与 EFI 均正常；安装器不创建磁盘 swap。
- 基础阶段包含 Git、chezmoi、LTS 和 Zen；未安装 Neovim、paru 或 base-devel，未自动应用 chezmoi。
- 硬盘实际启动 Zen `7.3.7-zen1-1-zen` 和 LTS `6.18.67-1-lts`。
- 仓库密钥初始化、第三方包、官方包和 AUR 字体实际下载安装成功。
- niri 配置验证通过；嵌套图形会话中 DMS 顶栏和 Kitty 实际显示，fcitx5 与自动平铺服务运行。
- PipeWire / WirePlumber 识别虚拟机音频设备和输出；未做主观听音与中文输入交互验收。
- Python `ihxnan` 模块导入成功，36 个 C++ 模板头文件链接生成成功。
- ZRAM 约 3.7 GiB、优先级 100；重启后 ZRAM 仍启用、Zswap 为 N。
- 重复和重启后 `chezmoi apply --force` 返回 0；未重新运行内容未变化的脚本。使用 force 是因为 fcitx5 运行时会修改受管配置，普通 apply 会要求交互确认。
- 重启后系统和用户服务无失败项，NetworkManager、sshd、libvirtd.socket 正常。
- 本地安装器 11 组检查、ZRAM 场景检查、模板链接 6 项检查和 diff 格式检查通过。

## 限制

- 当前 KVM 没有可用宿主渲染设备，原生 TTY niri 报软件 EGL 被拒绝。改用测试专用 Xvfb 上的嵌套 niri 完成图形显示检查，不能替代有 GPU 加速的原生桌面验收。Xvfb 不加入仓库依赖。
- 未测试保留其他操作系统的双启动安装、Wi-Fi 实机、显卡专有驱动或全部 Neovim 插件首次联网安装。ZRAM 不提供休眠恢复。
- 没有 age 私钥，按仓库规则跳过加密私有配置。
- 虚拟机保留用于复查；测试专用免密 sudo、自动登录与 SSH 授权已清理。

## Xvfb 补充验证

- 使用普通用户 SSH 会话启动 Xvfb 1280×800，再以 DISPLAY=:99 运行嵌套 niri（不加 --session）。
- 截图确认 DMS 顶栏、主题和 Alacritty 正常显示；Kitty 与 Alacritty 同时启动，IPC 确认自动平铺、切换焦点、浮动切换均正常。
- fcitx5 可切换到已配置的 shuangpin，自动平铺、PipeWire 和 WirePlumber 服务正常；未测试实际中文候选上屏。SSH 嵌套会话没有本地 seat 音频设备访问权限，本轮不作为音频设备验收。
- 发现 dsearch 的索引和扫描路径写死 /home/ihxnan，导致其他用户下退出；已改为 chezmoi homeDir 模板。以 tester 用户重新应用后，索引建立成功，搜索 contest 返回 Template/Template/contest.hpp。
- niri 配置再次验证通过，用户服务没有失败项。本轮没有测试原生 GPU 渲染。
- 测试截图保存在宿主 /tmp/chezmoi-xvfb-verify.png；虚拟机中的 niri-xvfb-test.log、dsearch-xvfb.log 保留供复查。

## 多 agent 审查后的补充修复验证

- 安装器在格式化前拒绝已有用户或同名组；安装器 13 组隔离检查通过。fresh 模式改用 --zap-all，在虚拟机内对 64 MiB 临时文件创建 MBR 分区，再清除并创建 GPT 分区；sgdisk -v 报告无问题，未操作虚拟磁盘设备。
- 在测试虚拟机实际安装 ripgrep、Node.js、npm、python-pip 和 sshfs，命令版本与 Python venv/pip 检查通过。这些依赖加入 chezmoi 包清单，ISO 基础安装保持最小范围。
- 新用户目录设置在 tester 用户下执行通过；xdg-user-dirs-update 后 Pictures 和 Music 仍分别指向 /home/tester/Pictures 与 /home/tester/Music，未退回主目录。两个隔离用例覆盖首次运行、重复执行和不执行配置中的 shell 命令。
- GTK 书签、Neovim server 提交路径及 yun 改用当前用户目录；yun 使用 mock 检查空格路径、参数和失败传播，未连接或挂载远程云盘。
- niri 补齐跨列补位同时启用 RTL 的回归，71 项离线检查通过；这三项新增检查未作为真实桌面场景计数。
- 这轮是针对修复的验证，未重新格式化并完整安装操作系统。

## 2026-12-15 分区大小专项测试

- 在 UEFI KVM 中启动 Arch ISO，使用独立 12 GiB 临时 qcow2 磁盘 `/dev/vda`；完整安装器从 root 所有、权限 600 的旧格式答案文件启动。
- 默认布局实际创建并格式化 EFI 512 MiB 和占用剩余空间的 Btrfs root，创建 `@`、`@home` 子卷；旧答案文件的输入顺序保持兼容。
- 手动布局使用 `--efi-size 768M --root-size 6G`，实际创建 768 MiB EFI 与 6 GiB root，约 5.2 GiB 保持未分配；`sgdisk -v` 检查无 GPT 问题。
- 默认布局的 root 末尾未落在 2048 扇区边界，`sgdisk -v` 给出对齐提示，同时报告 `No problems found`；剩余 2014 个扇区。分区创建、格式化和子卷步骤通过。
- pacstrap 下载软件包时停止本次专项测试；该轮未完成基础系统安装或启动验证。

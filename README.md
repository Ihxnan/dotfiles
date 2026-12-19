# dotfiles

使用 [chezmoi](https://www.chezmoi.io/) 管理的 Arch / CachyOS 个人配置，主要用于 niri + DMS / dux-shell 的 Wayland 桌面：

- **桌面**：niri、dms / dux-shell、fuzzel、satty、matugen、xsettingsd
- **终端**：kitty、alacritty、fish / zsh / bash、starship
- **编辑器**：Neovim、Vim
- **工具**：yazi、btop、cava、fcitx5、lazygit
- **AI 技能**：共享目录 `~/.agents/skills/` 下的 agent skills

仓库还包含个人脚本、SSH 设置和 C++ 算法模板。部分配置依赖个人路径、硬件及第三方桌面组件，迁移到其他机器前需要检查；包清单是当前环境的安装基础，不保证覆盖所有脚本的可选依赖。

## 前置要求

- Arch Linux、CachyOS 等 Arch 系发行版支持完整恢复，使用有 sudo 权限的普通用户运行 chezmoi。其他系统只应用用户配置文件。
- 初始化需要 `git` 和 `chezmoi`。完整恢复还需要 `sudo`，解密需要匹配仓库 recipient 的 age 私钥。Arch 系可先执行 `sudo pacman -S --needed git chezmoi age`。
- 默认 source 目录为 `~/.local/share/chezmoi`（遵循 `XDG_DATA_HOME`），也可用 `--source` 指定其他位置。[.chezmoi.toml.tmpl](.chezmoi.toml.tmpl) 保留初始化时实际使用的目录；实际位置以 `chezmoi source-path` 为准。
- 完整恢复需要联网，安装脚本会添加 archlinuxcn 和 shorin-arch 软件源。
- 自动平铺在 **niri 26.04** 验证，TOML 配置需要 **Python 3.11+**，服务托管需要用户 systemd。图形会话生命周期按 `niri --session` / 显示管理器的 niri 会话设计。

其他机器应用前还应检查：

- `private_dot_ssh/` 中的个人 SSH 配置、公钥和 `authorized_keys`；排除加密文件不会排除这些普通文件。
- niri 的 DMS 配置片段和模糊语法。`config.kdl` 引用了 `dms/alttab.kdl`、`dms/colors.kdl`、`dms/outputs.kdl` 等文件，其中部分由桌面组件维护，未纳入仓库；`blur.kdl` 也要求所用 niri 构建支持相应语法。准备桌面组件及这些文件后，先运行 `niri validate`。
- 固定路径及硬件接口，例如 `dot_local/bin/executable_init` 中的 `/home/ihxnan/...`，以及亮度脚本中的 `intel_backlight`。按本机情况修改或不应用对应文件。

## 用法

### 从 Arch ISO 安装基础系统

`archinstall.sh` 只在 x86_64 UEFI 模式启动的 Arch ISO 中以 root 运行，交互确认后会格式化指定的整盘或根分区。空盘安装可选择让 root 使用剩余空间（EFI 默认 512M），或手动设置 EFI 与 root 大小；手动方案留下的空间保持未分配。它负责磁盘/Btrfs 子卷、基础系统、Linux LTS 和 Zen 双内核与固件、GRUB、NetworkManager、用户和 sudo。全盘安装只创建 EFI 与 root 分区，不创建磁盘 swap；后续由 chezmoi 配置 ZRAM。额外预装 `git` 与 `chezmoi`，用于重启后的配置入口。不会自动执行 chezmoi apply。

ISO 阶段不再安装 `base-devel`、Neovim、内核头文件、paru 或 ZRAM，也不添加第三方仓库。内核头文件只有编译外部模块（如 DKMS）时才需要，按所用内核单独安装。

重启后登录创建的普通用户，用 NetworkManager 联网（有线通常自动连接；无线可用 `nmcli --ask device wifi connect SSID`），然后执行：

```bash
chezmoi init ihxnan --apply
```

chezmoi 负责桌面/开发软件、第三方仓库与签名密钥、AUR 字体及构建依赖、服务、个人配置和 ZRAM。它不会重新分区或重装引导器。`archinstall.sh` 与根目录测试被部署忽略，不会复制到用户主目录。

Arch 系完整恢复还会写入 Chromium 托管策略，联网启动 Chromium 时从 Chrome Web Store 自动安装 Vimium C、Competitive Companion、Carrot、CF Analytics 和 Tampermonkey。托管安装的扩展不能在浏览器中单独禁用或卸载；要停止强制安装，需先从仓库移除该设置钩子，再删除 `/etc/chromium/policies/managed/chezmoi-extensions.json` 并重启浏览器，否则下次 apply 会重建策略。可在 `chrome://policy` 检查策略是否生效。下载依赖能访问 `clients2.google.com`。

应用完成后重启，通过 Dux Greeter 图形登录界面选择 niri 会话。chezmoi 从 AUR 安装 `dux-greeter-bin`，写入 greetd 配置并启用开机登录；切换登录管理器只在下次启动生效，不中断当前桌面。原 greetd 配置首次覆盖前备份为 `/etc/greetd/config.toml.pre-chezmoi`。设置钩子还会在 `/etc/pam.d/greetd` 的登录规则后加入 GNOME Keyring 自动解锁规则，首次修改前备份为 `/etc/pam.d/greetd.pre-chezmoi`；使用与登录密码相同的密钥环密码，并在下次登录后生效。也可在本地 TTY 执行 `niri-session` 启动桌面。登录界面主题同步可在桌面中执行 `dms-greeter sync`（[上游文档](https://duxlabs.dev/docs/dms-greeter/installation)）。首次启动前缺少的 DMS 动态配置允许暂时跳过；安装后的兼容检查会验证 niri 配置，并按当前 niri 支持情况启用模糊和 supertab。虚拟机需要提供 niri 支持的图形加速；仅有软件 EGL 的虚拟显卡可能无法从 TTY 显示桌面。实际验证记录见 [KVM 验证记录](tests/KVM-validation.md)。

### 应用个人配置

首次安装可直接使用默认目录克隆并应用：

```bash
chezmoi init --apply ihxnan
```

具备 pacman、sudo 等工具且所需 AUR 软件包可用时，Arch 系系统会执行安装和设置钩子。非 Arch 系系统、缺少必要工具，或需要安装的 AUR 软件包无法从 AUR 查询时，本次只应用用户配置文件，不装包、不配置系统服务。条件恢复后再次运行 `chezmoi apply` 即可执行之前跳过的钩子。

在 Arch 服务器上也可以手动使用同一模式：

```bash
CHEZMOI_CONFIG_ONLY=1 chezmoi init --apply ihxnan
CHEZMOI_CONFIG_ONLY=1 chezmoi apply
```

此开关只对当前命令生效。进入完整恢复后，签名验证、软件包事务或服务配置失败仍会报错，可在排除故障后重试。

若想先检查配置，可以只初始化，再预览和应用：

```bash
chezmoi init ihxnan
chezmoi source-path
```

这一步没有 `--apply`，不会运行装包和头文件链接钩子。

有匹配的 age 私钥时，将其放在 `~/.config/chezmoi/key.txt`，再预览和应用：

```bash
# 将 /path/to/age-key.txt 替换为自己的私钥备份路径。
install -Dm600 /path/to/age-key.txt "$HOME/.config/chezmoi/key.txt"
chezmoi diff
chezmoi apply --dry-run --verbose
chezmoi apply
```

没有匹配私钥时，也可以显式排除全部加密文件：

```bash
chezmoi diff --exclude=encrypted
chezmoi apply --exclude=encrypted --dry-run --verbose
chezmoi apply --exclude=encrypted
```

当前 ignore 模板在 key 文件不存在时会跳过 SSH 私钥、fish secret 和加密的 `~/.local/bin/server`。已有 key 文件但密钥不匹配时仍应显式排除加密文件，详见[密钥与加密](#密钥与加密)。

如果希望先应用文件、暂不执行安装钩子：

```bash
chezmoi apply --exclude=scripts,encrypted --dry-run --verbose
chezmoi apply --exclude=scripts,encrypted
```

这仍会写入其他受管配置；软件包、桌面生成文件和服务的首次启动需要另行准备。

日常操作：

```bash
chezmoi status                  # 查看哪些受管文件有变化
chezmoi diff                    # 查看工作区与 source 的差异
chezmoi apply -n -v             # 预演 apply，不实际写入
chezmoi apply                   # 应用配置
chezmoi add ~/.config/foo       # 开始跟踪一个文件
chezmoi re-add ~/.config/foo    # 更新已受管文件，保留加密属性，不覆盖模板
chezmoi edit ~/.config/foo      # 直接编辑 source 中的受管文件
chezmoi cd                      # 进入 source 目录
chezmoi update                  # git pull 后自动 apply
```

无匹配 age 密钥时，为需要计算目标状态的命令添加 `--exclude=encrypted`。无目标参数的 `re-add` 会收入全部符合条件的本机改动，可能包含应用运行时产生的配置变化。

`chezmoi apply` 首次运行或 `run_onchange_*` 渲染内容变化时会执行对应脚本，可能安装软件包、修改 `/etc/pacman.conf`、启用服务或要求 sudo。内容未变化时不会每次重跑。`chezmoi update` 拉取后也会 apply，因此同样可能触发这些操作。

## 结构

chezmoi 命名规则：

- `dot_*` → 名称以 `.` 开头，例如 `dot_bashrc` → `~/.bashrc`
- `private_*` → 去掉 group/other 权限；普通文件通常为 `0600`，目录通常为 `0700`，可执行文件保留相应执行权限
- `executable_*` → 添加可执行权限
- `encrypted_*` → 使用 age 加密
- `*.tmpl` → Go 模板，apply 时渲染

主要文件：

```text
.
├── .chezmoi.toml.tmpl                              # age 加密、sourceDir、merge 工具
├── .chezmoiignore.tmpl                             # 忽略规则与无密钥时的降级处理
├── .chezmoidata/packages.yaml                      # 包清单、服务、用户组
├── archinstall.sh                                 # Arch ISO 基础安装入口，不部署
├── run_onchange_after_install-packages.sh.tmpl     # 装包与系统初始化
├── run_onchange_after_setup-browser.sh.tmpl        # 配置 Chromium 扩展安装策略
├── run_onchange_after_setup-system.sh.tmpl         # 装包后配置 ZRAM / Zswap
├── run_onchange_after_symlink-hpp.sh.tmpl          # 刷新 /usr/local/include 头文件链接
├── dot_agents/                                     # agent skills，安装到 ~/.agents
├── dot_config/                                     # 各应用配置
├── dot_local/bin/                                  # 个人命令行工具
├── Github/Template/                                # 部署到 ~/Github/Template 的算法模板
├── Pictures/                                       # 受管图片资源
├── private_dot_ssh/                                # SSH 配置、公钥、加密私钥
└── dot_bashrc / dot_zshrc / dot_vimrc / ...        # 各 shell 与编辑器配置
```

### 配置与脚本

- `.chezmoi.toml.tmpl`
  - `encryption = "age"`，身份文件为 `~/.config/chezmoi/key.txt`
  - `sourceDir` 保留初始化时的实际 source 目录，兼容默认目录与 `--source`
  - merge 冲突时使用 `nvim -d`
- `.chezmoiignore.tmpl`
  - 忽略 `lazy-lock.json`、`.git`、`AGENTS.md`、`README.md` 和 `*.log`
  - 未找到 age 私钥文件时，跳过 `~/.ssh/id_ed25519`、`~/.config/fish/conf.d/secret.fish` 和 `~/.local/bin/server`；其他加密目标仍需解密或显式排除
- `.chezmoidata/packages.yaml`
  - 按 `pacman` / `archlinuxcn` / `shorin` / `aur` 分组
  - 同时声明 `system_services`、`user_services`、`user_groups`
- `run_onchange_after_install-packages.sh.tmpl`
  - 按需添加 `archlinuxcn` 与 `shorin-arch` 仓库
  - 初始化 pacman 本地签名密钥，兼容尚未初始化密钥环的 Arch 容器；仓库密钥签名失败时中止安装
  - 从两个 HTTPS 公钥服务获取公钥，校验完整指纹后导入并本地签名
  - 执行 `pacman -Syu --noconfirm`，再按清单用 `--needed --noconfirm` 安装软件包
  - 启用 `sshd.service`、`libvirtd.socket` 和用户的 `pipewire-pulse.socket`，并把当前用户加入 `libvirt` 组；真实系统服务启动失败会中止，离线环境延迟到启动/登录，加入新组通常需要重新登录
  - JetBrains Maple Mono 字体从 AUR 安装（shorin 仓库已下架）；终端 AI 助手使用拆包后的 `miyu-tui`
  - AUR 清单非空且没有 `paru` 时，会通过 `paru-bin` 构建安装它
- `run_onchange_after_setup-system.sh.tmpl`
  - 在装包之后配置 ZRAM：容量等于内存、Zstd 压缩、swap 优先级 100
  - 用 systemd 服务在 ZRAM 创建前关闭 Zswap；不配置磁盘 swap 或休眠恢复
  - 已启用的 ZRAM 不会重启，新参数下次启动生效；容器中只写入配置并启用服务，重启后生效
- `dot_config/paru/paru.conf` 与各 shell / `environment.d` 配置
  - chezmoi 管理 paru 的 `BottomUp` 和 `EDITOR=nvim`；桌面环境变量重新登录后生效
- `run_onchange_after_setup-user-directories.sh.tmpl`
  - 创建配置中的 XDG 用户目录，避免新用户首次登录时 Pictures、Documents 等目录被重置为主目录；GTK 书签使用实际用户路径
  - 编辑器依赖由包清单提供 ripgrep、Node.js、npm 和 python-pip；云盘挂载脚本使用当前用户的 `~/YUN`，依赖 sshfs
- `run_onchange_after_symlink-hpp.sh.tmpl`
  - 对 source 的 `Github/Template/` 下 `.hpp`、`.py` 的文件名与内容计算校验和
  - 先以普通用户配置 Python，再通过 sudo 刷新 C++ 链接；只清理指向本模板目录的头文件链接
  - 文件缺失或 sudo 失败会返回错误，下次 apply 可以重试

### 应用配置

- `dot_config/niri/`：niri 主配置、dms 快捷键、脚本
- `dot_config/niri/scripts/`：`niri-binds`、`niri-force-kill-window`、`niri-pick`、`niri_tilemod.py`、`screenshot-sound.sh`
- `dot_config/niri/tilemod_config.toml` 与 `dot_config/systemd/user/niri-tilemod.service`：自动平铺参数和正式用户服务
- `dot_config/dms/settings.json`：Dux/DMS 设置界面的通用设置；在 Dux 中修改后用 `chezmoi re-add ~/.config/dms/settings.json` 更新仓库副本
- `dot_config/dms/plugins/weBlurBackdrop/`：已有的自定义插件；其他插件及其 `plugin_settings.json` 由用户在新系统自行安装和设置，`monitors.json` 留给本机生成
- DMS 运行时生成的 `~/.config/niri/dms/` 片段并非都由本仓库管理
- `dot_config/nvim/`：Neovim 配置，插件定义在 `lua/plugins/`
- `dot_config/yazi/`、`dot_config/btop/`、`dot_config/cava/`：TUI 工具配置
- `dot_config/fish/`、`dot_config/fcitx5/`、`dot_config/kitty/`、`dot_config/alacritty/`：shell、输入法与终端
- `dot_config/scripts/`：`matugen-update.sh`、`qute-reload.sh` 等辅助脚本
- `dot_local/bin/`：`dp`、`u`、`wp`、`quicksave`、`wf-recorder-menu` 等个人命令

### niri 自动平铺

使用本仓库修改后的 [niri_tilemod.py](dot_config/niri/scripts/executable_niri_tilemod.py)，上游来自 [heyoeyo/niri_tweaks](https://github.com/heyoeyo/niri_tweaks)。这是订阅 niri IPC 的独立脚本，不是 niri 自带功能。

当前设置针对普通平铺窗口：

- 只有一个平铺窗口时自动铺满；关闭或移走窗口后只剩一个时重新铺满。
- 只有一列时优先补出第二列，两列默认各占一半；即使第一列已堆叠多个窗口，也优先补出第二列。
- 第三个窗口优先加入开窗前的聚焦列，上下平分；第四个填另一列，形成 2×2。以后优先填聚焦列，满两行则找最近的单窗口列；距离相同优先左侧。所有列都没有空位时，在聚焦列右侧新开一列，列宽仍默认一半，可横向滚动。
- 两行上限约束自动补位；`Mod+A` / `Mod+D` 等手动合并、拆列和调宽结果会保留，已有三行以上的列不会被自动拆开，也不会继续自动加窗。高度由 niri 分配，应用最小尺寸和手动调整可能影响等分结果。
- 跨工作区移入单窗口或整列、浮动回到平铺也使用相同补位规则；整列可分配到不同的空位，剩余窗口保留为新列。不跟随焦点的移动会保留待处理事件，必要时等焦点恢复后再处理。
- 浮动窗口不计入平铺数量，重新进入平铺时参与布局；全屏和部分已最大化窗口会被保留，避免覆盖显式窗口规则。
- 同列堆叠窗口退出全屏后，会归回原列并恢复上下顺序；全屏期间移到其他工作区或切换浮动时取消归回。原分组记录保存在服务内存，需让服务在全屏前后持续运行。

#### 运行文件与参数

以下文件均由 chezmoi 管理；仅复制 TOML 文件无法启动脚本：

| source 文件 | 部署路径及作用 |
|---|---|
| [executable_niri_tilemod.py](dot_config/niri/scripts/executable_niri_tilemod.py) | `~/.config/niri/scripts/niri_tilemod.py`：平铺逻辑 |
| [tilemod_config.toml](dot_config/niri/tilemod_config.toml) | `~/.config/niri/tilemod_config.toml`：行为参数 |
| [niri-tilemod.service](dot_config/systemd/user/niri-tilemod.service) | `~/.config/systemd/user/niri-tilemod.service`：用户服务 |
| [config.kdl](dot_config/niri/config.kdl) | `~/.config/niri/config.kdl`：包含登录启动项 |

主要 TOML 参数如下，完整配置以文件为准：

```toml
[default]
num_stack = 2
fill_available_columns = true
column_bounds = [1, 1000]
allow_outer_stack = false
apply_to_moved_windows = true
maximize_solos_on_open = true
maximize_solos_on_close = true
collapse_solos_on_open = true
```

`fill_available_columns = true` 启用跨列寻找空位，`num_stack = 2` 限制自动补位的行数。关闭前者会回到原有的相邻列策略；开启时不使用 `allow_outer_stack` 或 `autostack_into_row_gaps` 扩大容量。窗口关闭或手动移动后不会为了凑 2×2 重新排列其他窗口。

脚本使用 Python 标准库，无第三方 Python 包依赖；TOML 需要 Python 3.11+。`notify-send` 用于桌面通知，由包清单中的 `libnotify` 提供。

如果只采用自动平铺，将上述脚本、TOML 和服务复制到相应位置，再把启动项合并进自己的 niri 配置。两列布局还需在现有 `layout` 中合并：

```kdl
layout {
    default-column-width { proportion 0.5; }
    center-focused-column "never"
}
```

#### 自启动与日常管理

启动链路是：**登录 niri → 导入当前会话环境 → systemd 用户服务 → Python 读取 TOML**。实际启动项为：

```kdl
spawn-sh-at-startup "systemctl --user daemon-reload && systemctl --user import-environment NIRI_SOCKET WAYLAND_DISPLAY && systemctl --user restart niri-tilemod.service"
```

服务使用 `%h` 定位家目录，以 `Restart=on-failure` 实现异常重启，通过 `PartOf=graphical-session.target` 随图形会话停止。它由 niri 登录启动项触发，**无需 `systemctl enable`**；`is-enabled` 显示 `static` 是正常的。不要同时保留直接运行 Python 的旧启动项，以免出现两个实例。

其他机器 apply 后重新登录 niri，即会走上述启动链路。首次在当前已运行的桌面中应用时，在 **niri 会话的终端**执行一次：

```bash
systemctl --user daemon-reload
systemctl --user import-environment NIRI_SOCKET WAYLAND_DISPLAY
systemctl --user restart niri-tilemod.service
```

后续查看状态、重启和查日志：

```bash
systemctl --user status niri-tilemod.service
systemctl --user restart niri-tilemod.service
journalctl --user -u niri-tilemod.service -n 30 --no-pager
```

修改 TOML 后打开总览可触发重载，无效重载保留上一份有效配置。修改 service 后先 `daemon-reload` 再重启。**普通 niri 配置热重载不会执行 `spawn-sh-at-startup`**；仅 apply 文件不代表当前进程已更新。

排查时先运行 `niri validate` 检查语法及 include 文件，再检查服务状态和 journal 中的 TOML 加载、IPC 连接信息。`NIRI_SOCKET` 必须来自当前会话，不能写死或复制其他机器的路径；同时检查是否有旧启动项或手动启动的重复实例。

#### 验证范围

[检查报告](dot_config/niri/scripts/tests/NIRI_TILEMOD_AUDIT.md) 记录了截至 2026-12-09 在 niri 26.04 单显示器环境中通过的 **71 项离线回归与 60 个真实桌面场景**。多显示器、热插拔和实体鼠标拖拽的全部路径未实测；待确认视角修复有 1 秒有效期，客户端长时间不响应时不保证自动回正。

应用相关文件后，针对部署后的脚本运行离线回归。`uv` 是此命令使用的开发工具，已列入包清单，但不是守护进程运行依赖；离线模式要求本机已有可用 Python：

```bash
uv run --offline --no-project --no-cache python -B -m unittest discover \
  -s "$HOME/.config/niri/scripts/tests" -v
```

真实检查使用部署后的脚本，需要服务已启动、桌面解锁，以及 kitty 和 grim；**会临时打开窗口并切换工作区**：

```bash
uv run --offline --no-project --no-cache python -B \
  ~/.config/niri/scripts/tests/audit_niri_tilemod_live.py
```

### agent skills

`dot_agents/` 会安装到 `~/.agents`，包含：

- `citation-management`
- `find-skills`
- `frontend-design`
- `git-advanced-workflows`
- `git-commit`
- `literature-review`
- `markitdown`
- `scientific-visualization`
- `scientific-writing`
- `statistical-analysis`
- `uv`

`dot_agents/dot_skill-lock.json` 部署为 `~/.agents/.skill-lock.json`，记录安装时的来源仓库、commit 与校验信息。它不会在 apply 时下载技能或安装运行依赖；本地修订也不一定与原始校验值相同。使用技能前查看各自的 `SKILL.md`。

新增用户技能默认安装到共享目录 `~/.agents/skills/`，再按需纳入 chezmoi；Codex 内置的 `~/.codex/skills/.system` 保持原位。

## 密钥与加密

- age recipient 写在 `.chezmoi.toml.tmpl`，需要匹配的私钥；任意新生成的 age key 无法解密现有文件。私钥保存在仓库之外。
- 受 age 加密的文件：
  - `private_dot_ssh/encrypted_private_id_ed25519.age` → `~/.ssh/id_ed25519`
  - `dot_config/fish/conf.d/encrypted_private_secret.fish.age` → `~/.config/fish/conf.d/secret.fish`
  - `dot_local/bin/encrypted_executable_server.age` → `~/.local/bin/server`
- 没有 `~/.config/chezmoi/key.txt` 时，ignore 规则会跳过上述三份文件并警告。也可以给 `diff`、预演和 apply 添加 `--exclude=encrypted`，显式排除全部加密文件。
- 私钥文件存在但无效时，不会触发“文件不存在”的降级规则；排除加密文件仍可使用。补齐正确私钥后重新预览和 apply 即可部署此前排除的文件。

## 维护

- 新增软件包：编辑 `.chezmoidata/packages.yaml`，渲染后的安装脚本变化会在下次 apply 时触发；安装使用 `--needed`，并会再次执行系统升级和服务配置
- 新增 dotfile：先用 `chezmoi add <path>`，再 `chezmoi cd` 提交
- 修改受管文件：改完本机文件后执行 `chezmoi re-add <path>`，或直接 `chezmoi edit`；模板应编辑 source
- 更新 agent skills：更新选定的共享技能后 `chezmoi add` 回 source，来源记录按实际安装方式维护；apply 不负责安装各技能的依赖
- Git 同步：`chezmoi add` / `re-add` 仅更新本地 source，不等于 Git 提交或推送。进入 source 后检查 `git status`、`git diff`，再提交和推送
- README：直接维护仓库根目录的 `README.md`；它被部署忽略规则排除，不需要 `chezmoi add ~/README.md`

## apply 的覆盖与系统改动

完整 apply 可能包含以下操作：

1. **替换 `$HOME` 下的受管文件**。先检查差异并备份或 `re-add` 要保留的本机修改；chezmoi 可能提示覆盖冲突，但不应将其当作备份工具。
2. **`symlink.py -c`** —— 清理 `/usr/local/include` 顶层指向本模板目录的 `.hpp` 链接；保留其他链接，遇到同名普通文件或无关链接时拒绝覆盖。目标名称去掉 `.hpp` 后缀，例如 `contest.hpp` 对应 `/usr/local/include/contest`。
3. **修改系统配置** —— 装包脚本会追加 `/etc/pacman.conf` 仓库、导入并签名 GPG key、执行 `pacman -Syu`、启用服务、修改用户组。
4. **自动执行脚本** —— `run_onchange_*` 会在模板内容或数据变化时随 apply 运行，可能直接触发上述系统级操作。

执行前务必预览：

```bash
chezmoi diff
chezmoi apply -n -v
```

头文件链接也可单独预览；以下命令只打印清理和链接计划，不执行删除或创建：

```bash
python3 ~/Github/Template/symlink.py --clean --dry-run --verbose
```

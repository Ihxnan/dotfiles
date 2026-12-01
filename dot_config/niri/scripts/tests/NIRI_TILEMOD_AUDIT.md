# niri_tilemod 操作检查记录

日期：2026-12-01。环境：niri 26.04，本机单显示器 eDP-1，逻辑分辨率 2048×1280，缩放 1.25。

本次检查使用以下行为设置；部署时这些设置由 `~/.config/niri/tilemod_config.toml` 提供：

```text
--num_stack 1000 --column_bounds 1 1000 --no_outer_stack --apply_to_moved_windows
```

## 部署与自启动

运行需要以下四个文件，均由 chezmoi 管理：

- `~/.config/niri/scripts/niri_tilemod.py`：脚本，需要 Python 3.11+ 才能读取 TOML；当前在 niri 26.04 验证。
- `~/.config/niri/tilemod_config.toml`：平铺参数。
- `~/.config/systemd/user/niri-tilemod.service`：正式 systemd 用户服务，异常退出后自动重启，随图形会话停止。
- `~/.config/niri/config.kdl`：登录启动项，重载服务定义、导入本次会话的 `NIRI_SOCKET` 和 `WAYLAND_DISPLAY`，再启动服务。

服务由 niri 的登录启动项触发，因此是 static unit，无须另外 `systemctl enable`。仅保留这个启动入口，不再直接启动另一份 Python 脚本。服务路径使用 `%h`，不会固定某个用户名或本次会话的 socket 路径。需要用户 systemd 可用。

其他机器应用 chezmoi 后，重新登录 niri 即会使用这套启动链路。首次在当前已运行的 niri 会话中应用时，可执行：

```bash
systemctl --user daemon-reload
systemctl --user import-environment NIRI_SOCKET WAYLAND_DISPLAY
systemctl --user restart niri-tilemod.service
```

日常重启及查看日志：

```bash
systemctl --user restart niri-tilemod.service
journalctl --user -u niri-tilemod.service -n 30 --no-pager
```

修改 TOML 后，打开总览可重新加载配置；修改服务定义后需先执行 `daemon-reload`。普通 niri 配置热重载不会重新执行登录启动项。

最终结果：49 项离线回归测试通过，37 个真实桌面场景通过。真实测试通过独立 app-id 的临时 kitty 窗口进行，检查窗口所属列、工作区、焦点和截图中的窗口背景颜色，以发现 IPC 列索引正确但窗口已滚出画面的情况。测试窗口均已关闭；已有用户窗口不作为移动或关闭对象。

## 实测覆盖

| 操作类别 | 场景数 | 检查内容 | 结果 |
|---|---:|---|---|
| 新建窗口 | 3 | 首窗口铺满、第二窗口平分、左右列分别接收新窗口 | 通过 |
| 跨工作区移入 | 8 | 目标左右列 × 单窗口/整列 × 跟随/不跟随焦点 | 通过 |
| 空工作区及单列目标 | 4 | 单窗口和整列移入空工作区、只有一列的工作区 | 通过 |
| 关闭窗口 | 5 | 左右独立窗口关闭、左右堆叠布局各位置关闭 | 通过 |
| 源工作区恢复 | 3 | 移走后剩单窗口铺满、不跟随移动且源仍有窗口 | 通过 |
| 浮动切换 | 3 | 平铺→浮动→平铺、移出平铺后剩余窗口铺满、关闭浮动窗口 | 通过 |
| 最大化及全屏 | 3 | 最大化列、最大化到边缘、全屏的往返操作 | 通过 |
| 手动布局 | 4 | 吞入/吐出、40%/60% 列宽后分别向左右列移入、换列后开窗 | 通过 |
| 连续操作 | 3 | 快速连开、连续关闭、跨工作区快速往返移动 | 通过 |
| 总览 | 1 | 进入/退出总览后布局、视角、焦点保持 | 通过 |

## 本轮发现并修复的问题

1. **不跟随移动后漏处理**：移动使源工作区变空时没有聚焦窗口，原代码丢弃了待处理事件。现在保留事件，待焦点可安全恢复后处理。
2. **浮动和平铺转换遗漏**：现在识别真正的浮动状态变化，回到平铺时按新 tile 处理，离开平铺时检查剩余单窗口。标题变化不会重复触发布局。
3. **浮动焦点影响目标列**：聚焦浮动窗口时不再通过临时聚焦左列回正视角，避免改变 niri 记住的平铺列。
4. **快速关闭后反复切换最大化**：连续关闭事件可能都看到旧尺寸。现在记住尚在等待尺寸确认的自动最大化；立即开新窗口时也等待尺寸确认，再进行 50% 拆分。
5. **手动最大化还原后左列不可见**：检测到两列从超出屏幕宽度恢复为可并排显示时，安排视角修复。窗口移走/关闭的源工作区也检查视角。
6. **失败动作的后续处理**：聚焦失败时停止后续依赖焦点的尺寸命令，避免修改其他窗口。事件流意外结束以错误退出，使 systemd 的异常重启策略生效。

## 回归检查

```bash
uv run --offline --no-project --no-cache python -B -m unittest discover -s scripts/tests -v
```

真实桌面检查会打开、切换和关闭临时窗口，需要桌面解锁：

```bash
uv run --offline --no-project --no-cache python -B scripts/tests/audit_niri_tilemod_live.py \
  --output /tmp/niri-tilemod-audit
```

`--match` 可筛选场景，例如 `--match follow-False` 或 `--match maximize`。最终完整实测原始记录位于 `/tmp/niri-tilemod-audit-verified/results.json`。

## 检查边界

- 当前仅有一台显示器，未做跨显示器移动、热插拔、不同缩放显示器之间的实测。
- 浮动/平铺转换通过 niri 动作实测；实体鼠标拖拽的全部路径未覆盖。
- RTL、堆叠上限、列范围、填补间隙、禁用选项及错误配置主要由离线测试覆盖；37 个桌面场景使用上面的现有启动参数。
- 视角修复与自动最大化的待确认记录有 1 秒有效期，防止过期操作影响后续手动调整；客户端长时间不响应尺寸请求时不保证自动回正。
- 测试通过表示本次覆盖的场景通过，不等于穷尽所有应用、事件时序和硬件组合。

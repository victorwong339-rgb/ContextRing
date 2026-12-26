# 隐私说明 / Privacy

适用于 ContextRing 0.4.0。应用本身不联网，不设账户、分析服务或遥测。下载安装和访问 GitHub 是独立操作。

| 数据来源 | 用途与默认行为 |
|---|---|
| Codex 桌面日志、窗口位置 | 匹配本地对话并定位浮窗。读取窗口元数据，不截取屏幕。 |
| ~/.codex/state_5.sqlite、session_index.jsonl | 默认显示真实标题。开启隐私模式后跳过标题索引和数据库标题字段，以临时编号显示，重启后编号可能变化。 |
| ~/.codex/sessions 下的会话日志 | 默认解析所选对话的用量、轮次与压缩事件。读取的原始数据块可能经过消息正文，不另存正文。跨对话统计默认关闭，启用后打开菜单可读取所有匹配的未归档本地会话。 |
| ~/.agents/skills、~/.codex/skills | 检测默认关闭。开启且触发预警时按需读取各直接子目录 SKILL.md 的前 4 KiB，按名称和描述匹配。 |

隐私模式只隐藏本工具中的标题和菜单开始时间，不会遮挡 Codex 本身、用量、压缩时间或已启用的技能名称。关闭前注意屏幕共享。菜单栏模式即使切换应用也可见。技能提示仅在选择复制时写入系统剪贴板，内容为技能名和预设文字，系统或剪贴板管理器可能留存或同步。发送前请自行确认来源。

位置、显示方式、语言、阈值和三个开关存在系统偏好中。运行时的编号映射、文件偏移、统计和事件时间保存在内存。关闭统计会取消后续扫描并清空汇总，已发起的读取可能完成。退出应用释放运行时数据。卸载和清除偏好的步骤见 [README](README.md)。不删除 Codex 自身记录。

## English

ContextRing 0.4.0 makes no network calls and has no accounts, analytics or telemetry. Downloads and visits to GitHub are separate.

- Desktop logs identify the active local route. Window metadata positions the panel without screen capture.
- The app normally reads titles from the local index and read-only SQLite database. Privacy mode skips those title sources and replaces titles with temporary numbers. It also hides chat start times in menu tooltips. It does not conceal the host app, token counts, compaction times or optional skill names. Menu bar mode stays visible across apps.
- The selected session log supplies token, turn and compaction events. Raw blocks may contain message text. The app does not save copies of messages. Cross-chat usage is off by default. Enabling it allows menu-triggered aggregation over all eligible local, unarchived sessions.
- Skill detection is off by default. When enabled under pressure, the app reads up to 4 KiB per supported local manifest. Selecting a copy action writes a skill name and fixed text to the system clipboard. The OS or clipboard tools may retain or sync it. Review the skill before sending.
- Display preferences, thresholds, language and switches persist in macOS defaults. Aliases, offsets, summaries and event times stay in memory. Disabling totals cancels further scanning and clears summaries. In-flight reads may finish. Quit to release runtime data. To reset settings after quitting, run `defaults delete io.github.context-ring.ContextRing`. Codex data is unaffected.

[Security reporting / 私密报告](SECURITY.md)

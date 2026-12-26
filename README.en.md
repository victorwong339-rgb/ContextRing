# ContextRing for macOS

[中文](README.md) · An independent floating context meter for local Codex desktop conversations. The UI is in Chinese. No API key, telemetry or network calls in the app.

## Install

Use macOS 13+ with Swift 5.9+ (tested on Apple Silicon, macOS 26). Run `xcode-select --install` in Terminal if you need Apple's Command Line Tools. Complete one local Codex desktop turn. Download the project via **Code → Download ZIP**, extract it, type `cd ` in Terminal, drag the extracted folder in and press Return. Run:

```bash
bash install.sh
```

This builds, signs locally, runs self-tests and launches `~/Applications/ContextRing.app`. Bring Codex to the foreground. Relaunch the app manually after logout. To uninstall, quit via the last right-click item and move the app to Trash. Repeat installation for upgrades.

## Controls and limitations

Click to collapse or expand, drag to reposition, hover for token counts. Right-click for 自动跟随 (follow), a named chat (pin monitoring without navigating), 更多对话 (more), 恢复右侧默认位置 (reset) or 退出 (quit). Default warning levels are 75% and 90%. The latest recorded request's total tokens divided by its reported context window is an estimate. Compaction can lower it. It does not measure billing quota.

The app reads local routing events in ~/Library/Logs/com.openai.codex and the default ~/.codex session_index.jsonl, state_5.sqlite and sessions directory. Raw files may contain messages. Never share them. Thresholds, position and display mode persist in user defaults. Only local desktop sessions with matching internal formats are supported. Multiple windows may follow the last routing event. If the meter is blank, switch chats or pin one and finish a new turn. An empty list may indicate incompatible storage. Tall composers may require manual repositioning.

Private review build. No open-source license granted yet.

## Version 0.2 menu guide

- Hover or open the menu for a rough turn estimate. Remaining capacity is divided by the mean of up to five positive changes between completed turns, rounded up. At least two changes are needed. Three turns or fewer triggers an early orange warning. Large tool responses can change this quickly.
- 压缩记录 lists local timestamps of explicit compacted events for the selected log. A compaction or capacity change resets forecast samples.
- 预警阈值 sets persistent orange and red thresholds in five-point steps. Red must be higher.
- 切换到菜单栏 replaces the panel with a persistent macOS menu bar percentage. Click it and choose 恢复浮窗 to return.
- 用量统计 aggregates today and this week (local Monday start) on menu open. It adds per-file cumulative token deltas, including cached inputs, for unarchived local vscode sessions. The first sample and counter resets count in full. Forks, archived chats and truncated histories can skew totals. Statistics stay in memory.

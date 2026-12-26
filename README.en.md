# ContextRing for macOS

[中文](README.md) · An independent floating context meter for local Codex desktop conversations. The UI is in Chinese. No API key, telemetry or network calls in the app.

## Install

Use macOS 13+ with Swift 5.9+ (tested on Apple Silicon, macOS 26). Run `xcode-select --install` in Terminal if you need Apple's Command Line Tools. Complete one local Codex desktop turn. Download the project via **Code → Download ZIP**, extract it, type `cd ` in Terminal, drag the extracted folder in and press Return. Run:

```bash
bash install.sh
```

This builds, signs locally, runs self-tests and launches `~/Applications/ContextRing.app`. Bring Codex to the foreground. Relaunch the app manually after logout. To uninstall, quit via the last right-click item and move the app to Trash. Repeat installation for upgrades.

## Controls and limitations

Click to collapse or expand, drag to reposition, hover for token counts. Right-click for 自动跟随 (follow), a named chat (pin monitoring without navigating), 更多对话 (more), 恢复右侧默认位置 (reset) or 退出 (quit). Orange at 75% suggests summarizing. Red at 90% suggests handing off. The latest recorded request's total tokens divided by its reported context window is an estimate. Compaction can lower it. It does not measure billing quota.

The app reads local routing events in ~/Library/Logs/com.openai.codex and the default ~/.codex session_index.jsonl, state_5.sqlite and sessions directory. Raw files may contain messages. Never share them. Position and display mode persist in user defaults. Only local desktop sessions with matching internal formats are supported. Multiple windows may follow the last routing event. If the meter is blank, switch chats or pin one and finish a new turn. An empty list may indicate incompatible storage. Tall composers may require manual repositioning.

Private review build. No open-source license granted yet.

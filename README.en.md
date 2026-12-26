# ContextRing for macOS

[中文](README.md) · An independent floating context meter for local Codex desktop conversations. Available in English and Simplified Chinese. No API key, telemetry or network calls in the app.

## Privacy & Data

**Real Codex titles remain visible by default.** Right-click the ring or click the menu bar percentage → **Privacy & Data**. All three switches start off and persist independently.

- **Privacy mode · Hide titles** replaces titles with temporary numbers and hides chat start times in menu tooltips. Turn it off to restore titles.
- **Detect local skills** enables optional skill suggestions under pressure.
- **Cross-chat usage** enables daily and weekly totals on menu open, refreshed at most once per minute. Turning it off clears summaries without disabling the active ring.

[Privacy](PRIVACY.md) · [Security and private reports](SECURITY.md)

## Install

Use macOS 13+ with Swift 5.9+ (tested on Apple Silicon, macOS 26). Run `xcode-select --install` in Terminal if you need Apple's Command Line Tools. Complete one local Codex desktop turn. Download the project via **Code → Download ZIP**, extract it, type `cd ` in Terminal, drag the extracted folder in and press Return. Run:

```bash
bash install.sh
```

This builds, signs locally, runs self-tests and launches `~/Applications/ContextRing.app`. Bring Codex to the foreground. Relaunch the app manually after logout. To uninstall, quit via the last right-click item and move the app to Trash. Repeat installation for upgrades.

## Controls and limitations

Click to collapse or expand, drag to reposition, hover for token counts. Right-click for Follow active chat, a named chat (pin monitoring without navigating), More chats, Reset position or Quit ContextRing. Default warning levels are 75% and 90%. The latest recorded request's total tokens divided by its reported context window is an estimate. Compaction can lower it. It does not measure billing quota.

The app reads local routing events in ~/Library/Logs/com.openai.codex and the default ~/.codex session_index.jsonl, state_5.sqlite and sessions directory. Raw files may contain messages. Never share them. Thresholds, position and display mode persist in user defaults. Only local desktop sessions with matching internal formats are supported. Multiple windows may follow the last routing event. If the meter is blank, switch chats or pin one and finish a new turn. An empty list may indicate incompatible storage. Tall composers may require manual repositioning.

Licensed under the [MIT License](LICENSE).

## Version 0.4.0 menu guide

Right-click the ring or click the menu bar percentage. Select **语言 / Language → English**, 简体中文 or System default. By default, Chinese is used for a Chinese system language and English otherwise. Your choice persists across launches. Chat titles are unchanged.

- Hover or open the menu for a rough turn estimate. Remaining capacity is divided by the mean of up to five positive changes between completed turns, rounded up. At least two changes are needed. Only percentage thresholds change colors. The menu bar uses a monochrome progress ring and the panel uses mint. At three estimated turns or fewer, a separate text hint appears. With default settings, 55% · ≈3 turns stays neutral and 80% turns orange regardless of the estimate. Large tool responses can change this quickly.
- Compactions lists local timestamps of explicit compacted events for the selected log. A compaction or capacity change resets forecast samples.
- Alerts sets persistent orange and red thresholds in five-point steps. Red must be higher.
- Use menu bar replaces the panel with a persistent macOS menu bar percentage. Click it and choose Show floating ring to return.
- When enabled, Usage aggregates today and this week (local Monday start) on menu open. It adds per-file cumulative token deltas, including cached inputs, for unarchived local vscode sessions. The first sample and counter resets count in full. Forks, archived chats and truncated histories can skew totals. Statistics stay in memory.

### Optional compaction hints

With skill detection enabled, at a warning threshold or with three or fewer turns estimated, ✦ appears if a local skill matches. Open the menu → Compact early · Copy prompt → choose a skill. Paste into the intended chat and review before sending. No automatic execution. Only this explicit action replaces the clipboard.

While under pressure, the app checks name and description keywords in the first 4 KiB of direct child SKILL.md manifests under ~/.agents/skills and ~/.codex/skills at most once every two minutes. Matches are suggestions, not proof of availability. Standalone plugins and custom locations are unsupported.

The app expects standard dated session paths with matching thread IDs. Logs, indexes and manifests must be regular files owned by the current user. Symlinks and multiply linked files are unsupported. Check the directory layout before changing permissions.

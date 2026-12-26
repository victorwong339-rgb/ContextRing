# Development

Run `bash build.sh` on macOS with Apple Command Line Tools. No third-party packages are required. It creates build/ContextRing.app and runs --check with synthetic records only. Use `swift format --in-place Sources/*.swift` with Swift 6.2 before review.

## Data flow

Sources/main.swift discovers desktop logs and tracks append offsets. The last timestamped local route selects a chat unless pinned. A read-only SQLite query resolves its path. Activity.swift incrementally reads complete JSONL lines on a serial utility queue. It retains at most 32 KiB per line for parsing. Run `build/ContextRing.app/Contents/MacOS/ContextRing --smoke` from a logged-in Mac desktop to test menu creation, threshold changes and mode switching in a separate preferences domain. AppKit renders a nonactivating panel. Foreground refresh checks file sizes, with slower discovery and catalog refresh.

## Manual acceptance

1. Start two local conversations. Change focus while one generates. Check that the title follows the active chat and counts use the latest request.
2. Pin a different title, change chats, then restore automatic following.
3. Check long menu labels, tooltips, drag, collapse, restart and foreground hiding.
4. Verify a missing or incomplete record does not crash the process. Check 75% and 90% colors with synthetic data in a test account.
5. For performance comparisons use matched workloads and elapsed times. Compare process CPU time deltas and resident memory after warm-up.

Report OS, client version, expected behavior and anonymized reproduction steps. Do not attach live session files, IDs, logs, database dumps, credentials or identifiable screenshots. Use private channels for sensitive reports.

## Review

Open a pull request against main. Review changes to file access, clipboard behavior, dependencies, network calls and scripts explicitly. New reviewable pushes invalidate prior approvals. Resolve review discussions before merging. Report sensitive problems via [SECURITY.md](SECURITY.md).

Verify real titles on a fresh launch. Toggle privacy mode and check the panel, menus and tooltips, then restore titles. Confirm that skill detection and totals start off and can be toggled independently.

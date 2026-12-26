# 0.4.0

- Keep real titles by default and offer an optional screen-sharing mode with temporary aliases.
- Make local skill detection and cross-chat totals opt-in. Limit summary refresh to once per minute.
- Validate session paths and reject linked inputs. Add privacy and private reporting guidance.

# 0.3.3

- Offer a local compaction skill prompt under context pressure when a matching manifest is present. Copy only on selection and leave sending to the user.

# 0.3.2

- Draw the translucent rounded panel directly on a transparent window to remove bright corner wedges. Test all four corners in both sizes and appearances.

# 0.3.1

- Use a native progress ring in the menu bar and a translucent floating panel.
- Show a separate estimate for the last three turns. Test both early forecasts and high usage with no imminent forecast.

# 0.3.0

- Switch between English and Simplified Chinese without restarting.
- Both indicators use percentage thresholds only. Turn estimates remain visible as text.
- Skip unrelated desktop log lines and avoid stale size checks when a record spans writes.
- Add tests for partial route events, language switching and the 55% / three-turn case.
- Adopt the MIT license.

# 0.2.0 · Private preview

- Estimate turns remaining and warn early at three turns or fewer.
- Inspect compaction timestamps and configure persistent warning levels.
- Switch between the floating panel and a macOS status item.
- Inspect daily and weekly token deltas across local sessions.
- Read appended session data asynchronously and test incomplete records and week boundaries.

# 0.1.0 · Private preview

- Local context percentage, remaining tokens and two warning levels.
- Automatic following, pinning, compact title menu and movable mini ring.
- Cached log discovery, bounded incremental reads and lower-frequency window checks.
- Local build, install script and synthetic self-tests.

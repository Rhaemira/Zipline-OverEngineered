# Zipline — Next-Gen pass

## Daily experience

- Added a real WidgetKit extension entry for Daily Zip alongside the existing Live Activity.
- Added Home Screen small, medium, and large widget layouts plus Lock Screen circular, rectangular, and inline variants.
- Added a compact App Group snapshot so widgets can show puzzle identity, board size, difficulty, streaks, and completion totals without reading the app's private data store.
- Added `zipline://daily` deep linking from widgets and notification taps.
- Added optional daily local reminders at a player-selected device-local time. Puzzle identity and streak rollover remain on Pacific time.
- Extracted daily identity, schedule, date rollover, and streak calculations into a shared deterministic calendar layer.
- Prevented a daily generation task that crosses midnight from replacing a newer day's puzzle.

## Product and polish

- Refined the home screen with an accent-lit background, material-based status and Daily Challenge surfaces, and smoother numeric/progress transitions.
- Expanded the Daily Challenge page with a refreshed hero, reset countdown, streak stats, milestone progress, achievement gallery, and puzzle archive.
- Added completion streak details and richer daily result sharing.
- Added widget/reminder setup guidance and release notes.

## Validation

The solver, daily generation, and widget/calendar regression scripts pass. All Swift sources pass syntax parsing; Xcode project and plist files pass structural validation.

A complete iOS app + extension build and simulator/device UI pass still needs to be run in Xcode. App Group signing must be enabled for both targets in the Apple Developer account used to sign the app; see `WIDGETS_AND_NOTIFICATIONS.md`.


## Android feature-parity refresh

- Added bounded per-worker exploration traces to both solver modes, including winner identification and per-worker node counts; the board displays the workers' explored paths.
- Added Replay Solution so the computed winning route can be replayed without running the solver a second time.
- Added the optional Live Puzzle Activity preference, persisted with the other settings and synchronized immediately when enabled or disabled.
- Added the Quick Play and Stats Arena WidgetKit widgets alongside Daily Zip and the existing Live Activity.
- Added daily-aware widget deep links: Quick Play opens the Daily Challenge until it is complete, then starts a new regular puzzle; Stats Arena links to both Daily and Quick Play.
- Published a compact App Group statistics snapshot. Stats Arena uses the same best-time selection rule as Android: prefer 6×6 Medium with walls, then fall back to the fastest recorded best time.
- Expanded widget and solver regression checks, and added a Swift regression workflow for pull requests.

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

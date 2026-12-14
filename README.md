# Zipline

Zipline is a native SwiftUI take on the classic Zip path puzzle. It includes an offline-first daily challenge series, puzzle generation, screenshot import, a constraint-aware solver, and Live Activity support.

## Highlights

- **Daily Challenge** — one deterministic puzzle per Pacific calendar day, shared by all installations running the same puzzle-generator version.
- **Streaks and archive** — completion history, current and longest on-time streaks, clean/assisted solve records, and replay of recent daily boards.
- **Offline-first** — daily boards are generated locally. No account, network request, or third-party service is required.
- **Puzzle cache** — generated daily boards are persisted as snapshots so a board already seen on a device remains exactly replayable.
- **LinkedIn import** — scan a screenshot through the existing board-recognition flow. See [LINKEDIN_DAILY_IMPORT.md](LINKEDIN_DAILY_IMPORT.md) for the integration boundary.
- **Solver** — sequential and parallel search with visible per-worker exploration traces, worker/node metrics, replayable solution playback, smart hints, and regression coverage.
- **Native iOS experience** — a refined SwiftUI home screen, haptics, dynamic appearance, an optional Live Puzzle Activity, and native WidgetKit surfaces.
- **Widget parity** — Daily Zip, Quick Play, and Stats Arena widgets mirror Android's daily, shortcut, and statistics surfaces; Lock Screen accessories remain available on iOS.
- **Daily reminders** — optional local notifications at a time selected in the device's local time zone.
- **Achievements** — unlockable milestones for first completions, streaks, clean solves, and long-term play.

## Daily puzzle identity

Daily rollover follows `America/Los_Angeles`, matching LinkedIn's published daily reset convention. Puzzle identity is derived from the ISO date key (`yyyy-MM-dd`) using FNV-1a to produce a stable seed.

Seeded generation uses Zipline's own explicitly specified SplitMix64 sampling helpers instead of the standard library's random convenience methods. Daily generation also uses a deterministic node budget rather than a wall-clock cutoff, avoiding device-speed-dependent boards.

The current challenge schedule varies board size and difficulty across the week. The local puzzle cache retains the 30 most recent complete puzzle snapshots, not just seeds. Older archive entries can be deterministically regenerated; snapshots preserve the exact board for recent replay even if generation logic is later revised.

## Build

Open `Zipline.xcodeproj` in Xcode and run the `Zipline` scheme on an iOS simulator or device. The project uses filesystem-synchronized Xcode groups, so new Swift files under `Zipline/`, `ZiplineWidgets/`, and `Shared/` are automatically included in the appropriate targets.

## Regression checks

From the repository root, run the three independent regression suites:

```bash
bash Scripts/verify-solver.sh
bash Scripts/verify-daily-challenge.sh
bash Scripts/verify-widget-snapshot.sh
```

The solver regression exercises 100 generated boards across multiple sizes and verifies valid complete routes for both solver modes. The daily regression verifies stable generation for a date, date-to-date seed changes, valid Hamiltonian routes, checkpoint ordering, wall avoidance, and exact snapshot serialization round-trips. The widget regression checks Pacific reset boundaries, puzzle identity, the shared difficulty schedule, and widget snapshot persistence.

## Widget setup

The app and widget extension share compact daily-progress and lifetime-statistics snapshots through the App Group `group.com.amiraliyazdani.zipline`. Confirm that this App Group is enabled for both bundle identifiers in the Apple Developer account used for signing. Xcode project entitlements are included for both targets. Widget deep links route to `zipline://daily` or `zipline://play`; the Quick Play widget switches to a regular puzzle after the current daily challenge is complete.

The notification reminder is optional and uses the device's local time zone. It does not change the Pacific-time puzzle reset. Replaying an expired archive puzzle does not retroactively repair a daily streak; on-time completions retain their streak eligibility even when a later replay is faster.

## LinkedIn integration boundary

Zipline does not automate a LinkedIn login, use private endpoints, or store session cookies. The public game page does not provide a documented puzzle-data API. Automatic first-party import should only be added if LinkedIn provides an authorized and stable feed. The current screenshot import remains the supported bridge.

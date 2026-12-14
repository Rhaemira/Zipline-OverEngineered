# Widgets and daily reminders

## Widget families

The `ZiplineWidgets` extension provides three Home Screen widgets alongside the native Live Activity:

- **Daily Zip** — small, medium, and large Home Screen layouts, plus circular, rectangular, and inline Lock Screen accessories.
- **Quick Play** — compact Home Screen shortcut. It opens the Daily Challenge until today's route is complete, then changes to a regular Quick Play entry point.
- **Stats Arena** — medium and large Home Screen layouts showing the daily puzzle, current streak, lifetime solved count, and best time, with separate Daily and Quick Play links.

The extension reads a deliberately small Codable daily snapshot, a compact statistics snapshot, and the selected accent color from the App Group. Accent changes in Settings are mirrored into every widget. It does not access the app's private defaults domain, open the puzzle cache, or regenerate the full board. The statistics snapshot contains only the solved count and best-time summary. Stats Arena uses the Android selection rule: prefer the 6×6 Medium-with-walls record, then fall back to the fastest recorded best time.

Daily Zip and Quick Play use the Pacific date identity. Quick Play opens `zipline://daily` until the current challenge has been completed; after that, it opens `zipline://play`. Stats Arena exposes both destinations. The app handles these URLs in its home view.

WidgetKit controls the actual refresh cadence. Zipline requests a refresh after the next midnight in `America/Los_Angeles`, and the app also asks WidgetKit to reload the affected timelines after puzzle completions, statistics changes, and accent changes. iOS may still defer timeline work according to its widget budget and device conditions. Widgets are glanceable summaries, not second-by-second clocks.

## App Group signing

Both targets include entitlements for:

`group.com.amiraliyazdani.zipline`

Before running on a physical device or archiving, make sure this group exists in the Apple Developer account associated with the project’s Team and is enabled for both App IDs:

1. Open the Apple Developer account's Certificates, Identifiers & Profiles section.
2. Create the App Group identifier `group.com.amiraliyazdani.zipline` if it does not already exist.
3. Enable the group for `com.amiraliyazdani.Zipline` and `com.amiraliyazdani.Zipline.ZiplineWidgets`.
4. In Xcode, select each target → Signing & Capabilities → App Groups and confirm the same group is checked.
5. Allow Xcode to refresh or regenerate the development provisioning profiles after enabling the capability.

The project contains the entitlements and capability metadata, but it cannot create the App Group in the developer portal or update a provisioning profile belonging to the developer account.

## Daily reminders

Reminders are opt-in. The player chooses a time in the device's local time zone; a repeating local notification is scheduled at that wall-clock time. The daily puzzle continues to roll over at midnight Pacific. The reminder time does not change puzzle identity or streak rules.

Tapping the notification routes to the Daily Challenge screen. If notification permission is denied, the setting is switched back off and Zipline offers a shortcut to the app's notification settings.

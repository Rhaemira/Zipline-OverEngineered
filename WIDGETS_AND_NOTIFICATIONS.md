# Widgets and daily reminders

## Widget families

`ZiplineDailyWidget` is included in the `ZiplineWidgets` extension alongside the existing Live Activity.

- Home Screen: small, medium, and large Daily Zip widgets. The large layout adds current/best streak and completion totals.
- Lock Screen: circular streak, rectangular daily challenge, and inline puzzle-number variants.
- Deep link: widgets open `zipline://daily` and route into the Daily Challenge screen.

The extension reads a deliberately small Codable snapshot and the selected accent color from the App Group. Accent changes in Settings are mirrored into the widget without exposing the app’s full puzzle history. It does not access the app's private defaults domain, open the puzzle cache, or regenerate the full board. If the app has never been launched, the widget still has a date-derived puzzle number and difficulty/size schedule; streak data appears after the app first publishes its snapshot.

WidgetKit controls the actual refresh cadence. Zipline requests a refresh after the next midnight in `America/Los_Angeles`, but iOS may defer timeline work according to its widget budget and device conditions. The widget is a glanceable summary, not a second-by-second clock.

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

# Zipline Next Gen — build fix

This hotfix resolves the widget target compile error:

- `ZiplineDailyWidget.swift` instantiated `ZipDailyWidgetView`, but the declared view type is `ZiplineDailyWidgetView`.
- The widget configuration now instantiates the declared type.

No project settings, bundle identifiers, signing settings, or entitlements were changed.

Open `Zipline.xcodeproj` and build the `Zipline` scheme. A full iOS build still needs to be run in Xcode on macOS.

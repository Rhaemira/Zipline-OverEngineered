//
//  ZipWidgetBridge.swift
//  Publishes the smallest useful daily summary to the WidgetKit extension.
//

import Foundation
import WidgetKit

@MainActor
enum ZipWidgetBridge {
    static func publishAccent(_ accent: ZipAccent) {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier) else { return }
        defaults.set(accent.rawValue, forKey: ZipWidgetSnapshot.accentStorageKey)
        reloadAllWidgets()
    }

    static func publish(_ snapshot: ZipWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier),
              let data = try? JSONEncoder().encode(snapshot) else {
            return
        }

        defaults.set(data, forKey: ZipWidgetSnapshot.storageKey)
        reloadAllWidgets()
    }

    static func publishStats(solvedCount: Int, bestTimeSeconds: Double?) {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier),
              let data = try? JSONEncoder().encode(
                ZipWidgetStatsSnapshot(
                    solvedCount: max(0, solvedCount),
                    bestTimeSeconds: bestTimeSeconds
                )
              ) else {
            return
        }

        defaults.set(data, forKey: ZipWidgetStatsSnapshot.storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "ZiplineStatsArenaWidget")
    }

    private static func reloadAllWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: "ZiplineDailyWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ZiplineQuickPlayWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ZiplineStatsArenaWidget")
    }
}

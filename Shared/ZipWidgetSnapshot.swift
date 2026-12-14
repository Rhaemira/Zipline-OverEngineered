//
//  ZipWidgetSnapshot.swift
//  Shared app-group payload used by Home Screen and Lock Screen widgets.
//

import Foundation

/// Small, versioned daily-progress payload. Widgets never load the app's puzzle model or history.
nonisolated struct ZipWidgetSnapshot: Codable, Equatable, Sendable {
    static let appGroupIdentifier = "group.com.amiraliyazdani.zipline"
    static let storageKey = "zip.widget.snapshot.v1"
    static let accentStorageKey = "zip.widget.accent"

    let dateKey: String
    let puzzleNumber: Int
    let boardSize: Int
    let difficulty: String
    let currentStreak: Int
    let longestStreak: Int
    let completionCount: Int
    let lastCompletionDateKey: String?

    var completedToday: Bool {
        lastCompletionDateKey == dateKey
    }
}


/// Compact summary used by the Stats Arena widget.
nonisolated struct ZipWidgetStatsSnapshot: Codable, Equatable, Sendable {
    static let storageKey = "zip.widget.stats.snapshot.v1"

    let solvedCount: Int
    let bestTimeSeconds: Double?
}

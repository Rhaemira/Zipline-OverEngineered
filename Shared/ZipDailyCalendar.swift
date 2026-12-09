//
//  ZipDailyCalendar.swift
//  Shared daily identity and schedule rules for the app and widgets.
//

import Foundation

/// The single source of truth for daily puzzle identity and Pacific-time rollover.
nonisolated enum ZipDailyCalendar {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    static func dateKey(for date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            parts.year ?? 2026,
            parts.month ?? 1,
            parts.day ?? 1
        )
    }

    static func date(from key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func puzzleNumber(for date: Date) -> Int {
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? date
        let target = calendar.startOfDay(for: date)
        let day = calendar.dateComponents([.day], from: start, to: target).day ?? 0
        return max(1, day + 1)
    }

    static func boardSize(for date: Date) -> Int {
        let ordinal = calendar.ordinality(of: .day, in: .era, for: date) ?? 1
        return switch ordinal % 7 {
        case 0: 7
        case 3, 5: 6
        case 2, 4: 6
        default: 5
        }
    }

    static func difficulty(for date: Date) -> String {
        let ordinal = calendar.ordinality(of: .day, in: .era, for: date) ?? 1
        return switch ordinal % 7 {
        case 0, 3, 5: "Hard"
        default: "Medium"
        }
    }

    /// Counts the active streak, allowing the current day to remain unfinished.
    /// If today's puzzle is not complete yet, yesterday is the anchor day.
    static func currentStreak(completedDateKeys: Set<String>, asOf date: Date) -> Int {
        let todayKey = dateKey(for: date)
        let anchorKey = completedDateKeys.contains(todayKey)
            ? todayKey
            : previousDateKey(before: date)
        guard var cursor = self.date(from: anchorKey) else { return 0 }

        var count = 0
        while completedDateKeys.contains(dateKey(for: cursor)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                break
            }
            cursor = previous
        }
        return count
    }

    /// Longest consecutive run across all eligible daily completion dates.
    static func longestStreak(completedDateKeys: Set<String>) -> Int {
        let dates = completedDateKeys.compactMap(date(from:)).sorted()
        guard !dates.isEmpty else { return 0 }

        var longest = 1
        var running = 1
        for pair in zip(dates, dates.dropFirst()) {
            if calendar.dateComponents([.day], from: pair.0, to: pair.1).day == 1 {
                running += 1
                longest = max(longest, running)
            } else {
                running = 1
            }
        }
        return longest
    }

    static func previousDateKey(before date: Date) -> String {
        let today = calendar.startOfDay(for: date)
        let previous = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
        return dateKey(for: previous)
    }

    static func nextMidnight(after date: Date) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(86_400)
    }
}

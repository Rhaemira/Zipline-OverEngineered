//
//  ZipDailyChallengeStore.swift
//  Zipline
//
//  Offline-first daily puzzle generation, history, and streak tracking.
//

import Foundation
import Observation

struct ZipDailyRecord: Codable, Identifiable, Sendable {
    let dateKey: String
    let completedAt: Date
    let elapsed: TimeInterval
    let hintsUsed: Int
    let usedSolution: Bool

    var id: String { dateKey }
    var isAssisted: Bool { hintsUsed > 0 || usedSolution }

    /// Archived replays count as puzzle completions, but cannot retroactively repair a streak.
    var isStreakEligible: Bool {
        ZipDailyPuzzleFactory.dateKey(for: completedAt) == dateKey
    }
}

@MainActor
@Observable
final class ZipDailyChallengeStore {
    private(set) var today: ZipDailyChallenge?
    private(set) var isLoading = false
    private(set) var records: [ZipDailyRecord] = []
    private var puzzleCache: [String: ZipDailyPuzzleSnapshot] = [:]

    private let recordsKey = "zip.daily.records.v1"
    private let puzzleCacheKey = "zip.daily.puzzle-cache.v1"

    nonisolated static var pacificCalendar: Calendar {
        ZipDailyPuzzleFactory.calendar
    }

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: recordsKey),
           let decoded = try? JSONDecoder().decode([ZipDailyRecord].self, from: data) {
            records = decoded.sorted { $0.dateKey > $1.dateKey }
        }
        if let data = defaults.data(forKey: puzzleCacheKey),
           let decoded = try? JSONDecoder().decode([String: ZipDailyPuzzleSnapshot].self, from: data) {
            puzzleCache = decoded
        }
    }

    var currentDateKey: String {
        ZipDailyPuzzleFactory.dateKey(for: .now)
    }

    var completedToday: Bool {
        records.contains { $0.dateKey == currentDateKey && $0.isStreakEligible }
    }

    private var streakEligibleDateKeys: Set<String> {
        Set(records.filter(\.isStreakEligible).map(\.dateKey))
    }

    var currentStreak: Int {
        ZipDailyCalendar.currentStreak(completedDateKeys: streakEligibleDateKeys, asOf: .now)
    }

    var longestStreak: Int {
        ZipDailyCalendar.longestStreak(completedDateKeys: streakEligibleDateKeys)
    }

    var completionCount: Int { records.count }
    var cleanCompletionCount: Int { records.filter { !$0.isAssisted }.count }
    var assistedCompletionCount: Int { records.filter(\.isAssisted).count }

    var nextStreakMilestone: Int? {
        [1, 3, 7, 14, 30, 60, 100].first { $0 > currentStreak }
    }

    func loadToday() async {
        let key = currentDateKey
        if today?.dateKey == key {
            publishWidgetSnapshot()
            return
        }
        isLoading = true
        if let cached = puzzleCache[key] {
            today = ZipDailyChallenge(dateKey: key, date: Self.date(from: key) ?? .now, puzzle: cached.puzzle)
            isLoading = false
            publishWidgetSnapshot()
            return
        }
        let date = Self.date(from: key) ?? .now
        let challenge = await Task.detached(priority: .userInitiated) {
            ZipDailyPuzzleFactory.makeChallenge(for: date)
        }.value

        // Generation may cross Pacific midnight. Never let yesterday's slower
        // task overwrite a newer daily challenge.
        guard currentDateKey == key else {
            await loadToday()
            return
        }

        cache(challenge)
        today = challenge
        isLoading = false
        publishWidgetSnapshot()
    }

    func challenge(for date: Date) async -> ZipDailyChallenge {
        let key = ZipDailyPuzzleFactory.dateKey(for: date)
        if let cached = puzzleCache[key] {
            return ZipDailyChallenge(dateKey: key, date: date, puzzle: cached.puzzle)
        }
        let challenge = await Task.detached(priority: .userInitiated) {
            ZipDailyPuzzleFactory.makeChallenge(for: date)
        }.value
        cache(challenge)
        return challenge
    }

    func recordCompletion(
        dateKey: String,
        elapsed: TimeInterval,
        hintsUsed: Int,
        usedSolution: Bool
    ) {
        let record = ZipDailyRecord(
            dateKey: dateKey,
            completedAt: .now,
            elapsed: elapsed,
            hintsUsed: hintsUsed,
            usedSolution: usedSolution
        )

        if let index = records.firstIndex(where: { $0.dateKey == dateKey }) {
            let previous = records[index]
            let upgradesStreakEligibility = record.isStreakEligible && !previous.isStreakEligible
            let improvesSameClass = record.isStreakEligible == previous.isStreakEligible && (
                (previous.isAssisted && !record.isAssisted) ||
                (previous.isAssisted == record.isAssisted && record.elapsed < previous.elapsed)
            )
            guard upgradesStreakEligibility || improvesSameClass else { return }
            records[index] = record
        } else {
            records.append(record)
        }

        records.sort { $0.dateKey > $1.dateKey }
        persist()
        publishWidgetSnapshot()
    }

    func record(for dateKey: String) -> ZipDailyRecord? {
        records.first { $0.dateKey == dateKey }
    }

    nonisolated static func dateKey(for date: Date) -> String {
        ZipDailyPuzzleFactory.dateKey(for: date)
    }

    nonisolated static func date(from key: String) -> Date? {
        ZipDailyPuzzleFactory.date(from: key)
    }

    private func cache(_ challenge: ZipDailyChallenge) {
        puzzleCache[challenge.dateKey] = ZipDailyPuzzleSnapshot(puzzle: challenge.puzzle)
        if puzzleCache.count > 30 {
            let retained = Set(puzzleCache.keys.sorted(by: >).prefix(30))
            puzzleCache = puzzleCache.filter { retained.contains($0.key) }
        }
        guard let data = try? JSONEncoder().encode(puzzleCache) else { return }
        UserDefaults.standard.set(data, forKey: puzzleCacheKey)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
    }

    private func publishWidgetSnapshot() {
        let key = currentDateKey
        let referenceDate = ZipDailyPuzzleFactory.date(from: key) ?? .now
        let activeChallenge = today.flatMap { $0.dateKey == key ? $0 : nil }
        let lastCompletion = records.first(where: \.isStreakEligible)?.dateKey
        let snapshot = ZipWidgetSnapshot(
            dateKey: key,
            puzzleNumber: activeChallenge?.number ?? ZipDailyCalendar.puzzleNumber(for: referenceDate),
            boardSize: activeChallenge?.puzzle.size ?? ZipDailyCalendar.boardSize(for: referenceDate),
            difficulty: activeChallenge?.puzzle.difficulty?.rawValue ?? ZipDailyCalendar.difficulty(for: referenceDate),
            currentStreak: currentStreak,
            longestStreak: longestStreak,
            completionCount: completionCount,
            lastCompletionDateKey: lastCompletion
        )
        ZipWidgetBridge.publish(snapshot)
    }
}

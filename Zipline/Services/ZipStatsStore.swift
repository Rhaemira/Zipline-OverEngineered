//
//  ZipStatsStore.swift
//  Zipline
//
//  Solved count and best times, kept in UserDefaults.
//

import Foundation
import Observation

@MainActor
@Observable
final class ZipStatsStore {

    struct Outcome {
        let isNewBest: Bool
        let best: TimeInterval?
    }

    private(set) var solvedCount: Int
    private(set) var bestTimes: [String: Double]

    private nonisolated static let solvedKey = "zip.stats.solved"
    private nonisolated static let bestKey = "zip.stats.best"

    init() {
        let defaults = UserDefaults.standard

        solvedCount = defaults.integer(forKey: Self.solvedKey)
        bestTimes = defaults.dictionary(forKey: Self.bestKey) as? [String: Double] ?? [:]
        publishWidgetStats()
    }

    nonisolated static func key(
        size: Int,
        difficulty: ZipDifficulty,
        hasWalls: Bool
    ) -> String {
        "\(size)x\(size)|\(difficulty.rawValue)|\(hasWalls ? "walls" : "open")"
    }

    func bestTime(
        size: Int,
        difficulty: ZipDifficulty,
        hasWalls: Bool
    ) -> TimeInterval? {
        bestTimes[Self.key(size: size, difficulty: difficulty, hasWalls: hasWalls)]
    }

    /// Records a finished puzzle. Only unassisted solves can set a best time.
    func recordCompletion(
        size: Int,
        difficulty: ZipDifficulty,
        hasWalls: Bool,
        time: TimeInterval,
        isEligibleForBest: Bool
    ) -> Outcome {

        solvedCount += 1
        UserDefaults.standard.set(solvedCount, forKey: Self.solvedKey)

        let key = Self.key(size: size, difficulty: difficulty, hasWalls: hasWalls)
        let previous = bestTimes[key]

        guard isEligibleForBest else {
            publishWidgetStats()
            return Outcome(isNewBest: false, best: previous)
        }

        if previous == nil || time < previous! {
            bestTimes[key] = time
            UserDefaults.standard.set(bestTimes, forKey: Self.bestKey)
            publishWidgetStats()
            return Outcome(isNewBest: true, best: time)
        }

        publishWidgetStats()
        return Outcome(isNewBest: false, best: previous)
    }

    func reset() {
        solvedCount = 0
        bestTimes = [:]

        UserDefaults.standard.removeObject(forKey: Self.solvedKey)
        UserDefaults.standard.removeObject(forKey: Self.bestKey)
        publishWidgetStats()
    }

    private func publishWidgetStats() {
        let preferred = bestTime(size: 6, difficulty: .medium, hasWalls: true)
        let best = preferred ?? bestTimes.values.min()
        ZipWidgetBridge.publishStats(
            solvedCount: solvedCount,
            bestTimeSeconds: best
        )
    }
}

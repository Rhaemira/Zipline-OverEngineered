//
//  ZipAchievementCatalog.swift
//  Derived achievements for the daily challenge collection.
//

import Foundation

struct ZipAchievement: Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let progress: Int
    let target: Int

    var isUnlocked: Bool { progress >= target }
    var fractionCompleted: Double { min(1, Double(progress) / Double(max(target, 1))) }
}

enum ZipAchievementCatalog {
    static func achievements(from store: ZipDailyChallengeStore) -> [ZipAchievement] {
        [
            ZipAchievement(
                id: "first-route",
                title: "First Route",
                detail: "Complete your first daily puzzle",
                symbol: "point.topleft.down.curvedto.point.bottomright.up",
                progress: store.completionCount,
                target: 1
            ),
            ZipAchievement(
                id: "steady-hands",
                title: "Steady Hands",
                detail: "Complete 3 daily puzzles in a row",
                symbol: "flame.fill",
                progress: store.longestStreak,
                target: 3
            ),
            ZipAchievement(
                id: "week-warrior",
                title: "Week Warrior",
                detail: "Reach a 7-day streak",
                symbol: "calendar.badge.checkmark",
                progress: store.longestStreak,
                target: 7
            ),
            ZipAchievement(
                id: "month-of-focus",
                title: "Month of Focus",
                detail: "Reach a 30-day streak",
                symbol: "medal.fill",
                progress: store.longestStreak,
                target: 30
            ),
            ZipAchievement(
                id: "clean-lines",
                title: "Clean Lines",
                detail: "Finish 10 daily puzzles without hints",
                symbol: "checkmark.seal.fill",
                progress: store.cleanCompletionCount,
                target: 10
            ),
            ZipAchievement(
                id: "century-club",
                title: "Century Club",
                detail: "Complete 100 daily puzzles",
                symbol: "crown.fill",
                progress: store.completionCount,
                target: 100
            )
        ]
    }
}

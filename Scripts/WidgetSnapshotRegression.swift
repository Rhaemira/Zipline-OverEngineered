import Foundation

@main
struct WidgetSnapshotRegression {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!

        let beforeReset = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 23, minute: 59))!
        let afterReset = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 0, minute: 1))!

        expect(ZipDailyCalendar.dateKey(for: beforeReset) == "2026-12-08", "Pacific date key before midnight")
        expect(ZipDailyCalendar.dateKey(for: afterReset) == "2026-12-09", "Pacific date key after midnight")
        expect(ZipDailyCalendar.previousDateKey(before: afterReset) == "2026-12-08", "Previous Pacific date")
        expect(ZipDailyCalendar.dateKey(for: ZipDailyCalendar.nextMidnight(after: beforeReset)) == "2026-12-09", "Next Pacific reset")
        let midday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        expect(ZipDailyCalendar.puzzleNumber(for: midday) == ZipDailyCalendar.puzzleNumber(for: calendar.date(byAdding: .minute, value: 20, to: midday)!), "Stable daily puzzle number")
        expect(ZipDailyCalendar.puzzleNumber(for: afterReset) == ZipDailyCalendar.puzzleNumber(for: beforeReset) + 1, "Daily puzzle number increments at reset")

        let springDST = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let autumnDST = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        expect(ZipDailyCalendar.dateKey(for: ZipDailyCalendar.nextMidnight(after: springDST)) == "2026-03-09", "Spring daylight-saving rollover")
        expect(ZipDailyCalendar.dateKey(for: ZipDailyCalendar.nextMidnight(after: autumnDST)) == "2026-11-02", "Autumn daylight-saving rollover")

        for offset in 0..<45 {
            let date = calendar.date(byAdding: .day, value: offset, to: beforeReset)!
            let size = ZipDailyCalendar.boardSize(for: date)
            let difficulty = ZipDailyCalendar.difficulty(for: date)
            expect((5...7).contains(size), "Supported daily board size")
            expect(["Medium", "Hard"].contains(difficulty), "Supported daily difficulty")
            expect(size == ZipDailyCalendar.boardSize(for: date), "Deterministic board-size schedule")
            expect(difficulty == ZipDailyCalendar.difficulty(for: date), "Deterministic difficulty schedule")
        }

        // Streak continuity: an unfinished current day keeps yesterday's run alive.
        let streakDate = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        let threeDayRun: Set<String> = ["2026-12-05", "2026-12-06", "2026-12-07"]
        expect(ZipDailyCalendar.currentStreak(completedDateKeys: threeDayRun, asOf: streakDate) == 3,
               "An unfinished day preserves the streak through yesterday")

        var fourDayRun = threeDayRun
        fourDayRun.insert("2026-12-08")
        expect(ZipDailyCalendar.currentStreak(completedDateKeys: fourDayRun, asOf: streakDate) == 4,
               "Completing today extends the active streak")
        expect(ZipDailyCalendar.longestStreak(completedDateKeys: fourDayRun) == 4,
               "Longest streak counts consecutive eligible dates")

        let brokenRun = Set(["2026-12-01", "2026-12-02", "2026-12-05", "2026-12-06", "2026-12-07"])
        expect(ZipDailyCalendar.longestStreak(completedDateKeys: brokenRun) == 3,
               "Longest streak ignores gaps and retains the longest segment")
        let expiredRun = Set(["2026-12-05", "2026-12-06"])
        expect(ZipDailyCalendar.currentStreak(completedDateKeys: expiredRun, asOf: streakDate) == 0,
               "A streak expires after an uncompleted day is missed")

        let snapshot = ZipWidgetSnapshot(
            dateKey: "2026-12-08",
            puzzleNumber: 342,
            boardSize: 6,
            difficulty: "Hard",
            currentStreak: 4,
            longestStreak: 8,
            completionCount: 19,
            lastCompletionDateKey: "2026-12-08"
        )
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(ZipWidgetSnapshot.self, from: data)
        expect(decoded == snapshot, "Widget snapshot round-trip")
        expect(decoded.completedToday, "Today's completion state")

        let statsSnapshot = ZipWidgetStatsSnapshot(
            solvedCount: 127,
            bestTimeSeconds: 48.5
        )
        let statsData = try JSONEncoder().encode(statsSnapshot)
        let restoredStats = try JSONDecoder().decode(ZipWidgetStatsSnapshot.self, from: statsData)
        expect(restoredStats == statsSnapshot, "Stats widget snapshot round-trip")
        expect(restoredStats.solvedCount == 127, "Stats widget solved count")
        expect(restoredStats.bestTimeSeconds == 48.5, "Stats widget best time")

        print("Widget regression passed: Pacific resets, daily identity, streak continuity, and daily/stats snapshot persistence.")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ label: String) {
        guard condition() else {
            fputs("FAIL: \(label)\n", stderr)
            exit(1)
        }
    }
}

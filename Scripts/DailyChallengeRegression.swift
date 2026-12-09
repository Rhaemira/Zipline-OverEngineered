import Foundation

@main
struct DailyChallengeRegression {
    static func main() async {
        let calendar = ZipDailyPuzzleFactory.calendar
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!
        let first = ZipDailyPuzzleFactory.makeChallenge(for: date)
        let second = ZipDailyPuzzleFactory.makeChallenge(for: date)

        precondition(first.dateKey == "2026-12-08")
        precondition(first.number == ZipDailyCalendar.puzzleNumber(for: date))
        precondition(first.puzzle.size == ZipDailyCalendar.boardSize(for: date))
        precondition(first.puzzle.difficulty?.rawValue == ZipDailyCalendar.difficulty(for: date))
        precondition(first.id == second.id)
        precondition(first.puzzle == second.puzzle, "Daily generation must be deterministic")
        precondition((4...8).contains(first.puzzle.size))
        precondition(first.puzzle.checkpoints[1] != nil)
        precondition(first.puzzle.checkpoints[first.puzzle.checkpoints.count] != nil)
        precondition(first.puzzle.solution.count == first.puzzle.cellCount)
        precondition(Set(first.puzzle.solution).count == first.puzzle.cellCount)
        precondition(first.puzzle.solution.first == first.puzzle.checkpoints[1])
        precondition(first.puzzle.solution.last == first.puzzle.checkpoints[first.puzzle.checkpoints.count])
        for (left, right) in zip(first.puzzle.solution, first.puzzle.solution.dropFirst()) {
            precondition(left.isAdjacent(to: right))
            precondition(!first.puzzle.hasWall(between: left, and: right))
        }
        var checkpointCursor = 0
        for point in first.puzzle.solution {
            if let number = first.puzzle.number(at: point) {
                checkpointCursor += 1
                precondition(number == checkpointCursor)
            }
        }
        let snapshot = ZipDailyPuzzleSnapshot(puzzle: first.puzzle)
        let encoded = try! JSONEncoder().encode(snapshot)
        let restored = try! JSONDecoder().decode(ZipDailyPuzzleSnapshot.self, from: encoded)
        precondition(restored.puzzle == first.puzzle, "Puzzle cache must round-trip exactly")

        let formatter = ISO8601DateFormatter()
        let beforePacificMidnight = formatter.date(from: "2026-12-08T07:30:00Z")!
        let afterPacificMidnight = formatter.date(from: "2026-12-08T08:30:00Z")!
        precondition(ZipDailyPuzzleFactory.dateKey(for: beforePacificMidnight) == "2026-12-07")
        precondition(ZipDailyPuzzleFactory.dateKey(for: afterPacificMidnight) == "2026-12-08")

        let nextDate = calendar.date(byAdding: .day, value: 1, to: date)!
        let next = ZipDailyPuzzleFactory.makeChallenge(for: nextDate)
        precondition(next.dateKey != first.dateKey)
        precondition(next.number == first.number + 1)
        precondition(next.puzzle.seed != first.puzzle.seed)

        print("Passed: deterministic daily generation, date identity, board bounds, and day-to-day seed changes.")
    }
}

import Foundation

@main
struct ZipSolverRegression {
    static func main() async throws {
        try validateGameplayParity()
        try validateHintFastPath()
        try validateWorkerCountParity()

        var checked = 0

        for size in 4...8 {
            for seed in 1...20 {
                let puzzle = ZipPuzzle.generate(
                    size: size,
                    difficulty: seed.isMultiple(of: 2) ? .medium : .hard,
                    seed: UInt64(seed * 101 + size),
                    wallsEnabled: !seed.isMultiple(of: 3)
                )

                let sequential = try ZipSolver.solveSequential(
                    size: puzzle.size,
                    checkpoints: puzzle.checkpoints,
                    walls: puzzle.walls
                )

                let parallel = try await ZipSolver.solveParallel(
                    size: puzzle.size,
                    checkpoints: puzzle.checkpoints,
                    walls: puzzle.walls
                )

                try validate(sequential.solution, for: puzzle, label: "sequential")
                try validate(parallel.solution, for: puzzle, label: "parallel")
                try validateTraces(sequential.metrics, for: puzzle, label: "sequential")
                try validateTraces(parallel.metrics, for: puzzle, label: "parallel")
                checked += 1
            }
        }

        print("Passed: \(checked) generated puzzles; both solver modes returned valid complete routes.")
    }

    private static func validateWorkerCountParity() throws {
        guard ZipWorkerPool.workerCount == 4 else {
            throw Failure(message: "workers: parallel mode must use exactly four logical workers.")
        }
    }

    private static func validateGameplayParity() throws {
        let start = GridPoint(row: 0, column: 0)
        let earlyFinish = GridPoint(row: 0, column: 1)
        let puzzle = ZipPuzzle(
            size: 4,
            checkpoints: [1: start, 2: earlyFinish],
            solution: [],
            seed: 1
        )
        var game = ZipGame(puzzle: puzzle)
        guard game.move(to: start) == .accepted else {
            throw Failure(message: "gameplay: checkpoint 1 should start the route.")
        }
        guard game.move(to: earlyFinish) == .rejected else {
            throw Failure(message: "gameplay: final checkpoint was accepted before the board was filled.")
        }

        let backtrackPuzzle = ZipPuzzle(
            size: 4,
            checkpoints: [
                1: GridPoint(row: 0, column: 0),
                2: GridPoint(row: 3, column: 3)
            ],
            solution: [],
            seed: 2
        )
        var backtrackGame = ZipGame(puzzle: backtrackPuzzle)
        _ = backtrackGame.move(to: GridPoint(row: 0, column: 0))
        _ = backtrackGame.move(to: GridPoint(row: 0, column: 1))
        _ = backtrackGame.move(to: GridPoint(row: 1, column: 1))
        guard backtrackGame.move(to: GridPoint(row: 0, column: 0)) == .backtracked,
              backtrackGame.path == [GridPoint(row: 0, column: 0)] else {
            throw Failure(message: "gameplay: diagonal corner-cut backtracking does not match Android.")
        }
    }

    private static func validateHintFastPath() throws {
        let route = [
            GridPoint(row: 0, column: 0),
            GridPoint(row: 0, column: 1),
            GridPoint(row: 0, column: 2),
            GridPoint(row: 0, column: 3),
            GridPoint(row: 1, column: 3),
            GridPoint(row: 1, column: 2),
            GridPoint(row: 1, column: 1),
            GridPoint(row: 1, column: 0),
            GridPoint(row: 2, column: 0),
            GridPoint(row: 2, column: 1),
            GridPoint(row: 2, column: 2),
            GridPoint(row: 2, column: 3),
            GridPoint(row: 3, column: 3),
            GridPoint(row: 3, column: 2),
            GridPoint(row: 3, column: 1),
            GridPoint(row: 3, column: 0)
        ]
        let puzzle = ZipPuzzle(
            size: 4,
            checkpoints: [1: route[0], 2: route[route.count - 1]],
            solution: route,
            seed: 91
        )
        let prefix = Array(route.prefix(5))
        let hint = ZipHintEngine.makeHint(puzzle: puzzle, path: prefix)
        let expected = [prefix[prefix.count - 1]] +
            Array(route.dropFirst(prefix.count).prefix(ZipHintEngine.lookahead))
        guard hint.kind == .next, hint.cells == expected else {
            throw Failure(message: "hints: a valid solution prefix should use the immediate known-route hint.")
        }
    }

    private static func validateTraces(
        _ metrics: ZipSolveMetrics,
        for puzzle: ZipPuzzle,
        label: String
    ) throws {
        guard metrics.workerCount >= 1, !metrics.workerTraces.isEmpty else {
            throw Failure(message: "\(label): worker exploration trace is missing.")
        }

        if metrics.mode == .sequential && metrics.workerCount != 1 {
            throw Failure(message: "\(label): sequential mode must report exactly one worker.")
        }

        let workerIDs = metrics.workerTraces.map { $0.workerIndex }
        guard Set(workerIDs).count == workerIDs.count else {
            throw Failure(message: "\(label): worker identifiers are not unique.")
        }

        guard metrics.workerTraces.contains(where: { $0.isWinner }) else {
            throw Failure(message: "\(label): no winning worker was identified.")
        }

        for worker in metrics.workerTraces {
            for frame in worker.frames {
                guard frame.count <= puzzle.cellCount,
                      frame.allSatisfy({
                          (0..<puzzle.size).contains($0.row) &&
                          (0..<puzzle.size).contains($0.column)
                      }) else {
                    throw Failure(
                        message: "\(label): worker \(worker.workerIndex) produced an invalid trace frame."
                    )
                }

                for (first, second) in zip(frame, frame.dropFirst()) {
                    guard first.isAdjacent(to: second),
                          !puzzle.walls.contains(ZipWall(first, second)) else {
                        throw Failure(
                            message: "\(label): worker \(worker.workerIndex) trace crosses a wall or jumps cells."
                        )
                    }
                }
            }
        }
    }

    private static func validate(
        _ route: [GridPoint],
        for puzzle: ZipPuzzle,
        label: String
    ) throws {
        guard route.count == puzzle.cellCount,
              Set(route).count == puzzle.cellCount else {
            throw Failure(message: "\(label): route does not visit every cell exactly once.")
        }

        guard route.first == puzzle.checkpoints[1],
              route.last == puzzle.checkpoints[puzzle.checkpoints.count] else {
            throw Failure(message: "\(label): route has incorrect endpoints.")
        }

        for (first, second) in zip(route, route.dropFirst()) {
            guard first.isAdjacent(to: second),
                  !puzzle.walls.contains(ZipWall(first, second)) else {
                throw Failure(message: "\(label): route crosses a wall or makes a non-adjacent move.")
            }
        }

        var expectedCheckpoint = 1
        for point in route {
            if let number = puzzle.number(at: point) {
                guard number == expectedCheckpoint else {
                    throw Failure(message: "\(label): checkpoints are not visited in order.")
                }
                expectedCheckpoint += 1
            }
        }

        guard expectedCheckpoint == puzzle.checkpoints.count + 1 else {
            throw Failure(message: "\(label): one or more checkpoints were skipped.")
        }
    }

    private struct Failure: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
        init(message: String) { self.message = message }
    }
}

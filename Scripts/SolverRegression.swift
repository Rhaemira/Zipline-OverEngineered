import Foundation

@main
struct ZipSolverRegression {
    static func main() async throws {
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
                checked += 1
            }
        }

        print("Passed: \(checked) generated puzzles; both solver modes returned valid complete routes.")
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

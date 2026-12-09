//
//  ZipSolver.swift
//  Zipline
//
//  Exact route search used for manual boards, hints and for checking that
//  generated puzzles have a single solution.
//

import Foundation

// MARK: - Result

nonisolated struct ZipSolverResult: Sendable {
    var solutions: [[GridPoint]]
    var hitLimit: Bool
    var nodes: Int
}

// MARK: - Solver

nonisolated enum ZipSolver {

    nonisolated enum SolverError: LocalizedError, Equatable {
        case invalidBoard(String)
        case noSolution
        case searchLimitReached

        var errorDescription: String? {
            switch self {
            case .invalidBoard(let message):
                message
            case .noSolution:
                "No valid route exists for this board. Check the numbers and walls."
            case .searchLimitReached:
                "This board is too open-ended to solve quickly. Try adding more numbers or walls."
            }
        }
    }

    // MARK: Validation

    static func validate(
        size: Int,
        checkpoints: [Int: GridPoint]
    ) throws {

        guard (4...8).contains(size) else {
            throw SolverError.invalidBoard(
                "Board size must be between 4×4 and 8×8."
            )
        }

        guard checkpoints.count >= 2 else {
            throw SolverError.invalidBoard(
                "Add at least two numbered checkpoints."
            )
        }

        let missing = (1...checkpoints.count).first {
            checkpoints[$0] == nil
        }

        if let missing {
            throw SolverError.invalidBoard(
                "Checkpoint \(missing) is missing. Numbers must run 1, 2, 3… with no gaps."
            )
        }

        var occupied = Set<GridPoint>()

        for (number, point) in checkpoints {
            guard (0..<size).contains(point.row),
                  (0..<size).contains(point.column) else {
                throw SolverError.invalidBoard(
                    "Checkpoint \(number) is outside the board."
                )
            }

            guard occupied.insert(point).inserted else {
                throw SolverError.invalidBoard(
                    "Two checkpoints cannot occupy the same cell."
                )
            }
        }
    }

    // MARK: Convenience

    static func solve(
        size: Int,
        checkpoints: [Int: GridPoint],
        walls: Set<ZipWall> = [],
        nodeLimit: Int = 2_000_000
    ) throws -> [GridPoint] {

        try validate(size: size, checkpoints: checkpoints)

        let result = search(
            size: size,
            checkpoints: checkpoints,
            walls: walls,
            nodeLimit: nodeLimit,
            maxSolutions: 1
        )

        if let solution = result.solutions.first {
            return solution
        }

        throw result.hitLimit
            ? SolverError.searchLimitReached
            : SolverError.noSolution
    }

    // MARK: Search

    /// Depth-first search for routes that visit every cell, hit the
    /// checkpoints in order, avoid walls and end on the last checkpoint.
    ///
    /// - Parameters:
    ///   - prefix: Cells already visited (the player's route so far).
    ///     An empty prefix starts at checkpoint 1.
    ///   - nodeLimit: Gives up (`hitLimit == true`) after this many nodes.
    ///   - maxSolutions: Stops as soon as this many routes were found.
    static func search(
        size: Int,
        checkpoints: [Int: GridPoint],
        walls: Set<ZipWall> = [],
        prefix: [GridPoint] = [],
        nodeLimit: Int,
        maxSolutions: Int
    ) -> ZipSolverResult {

        var outcome = ZipSolverResult(
            solutions: [],
            hitLimit: false,
            nodes: 0
        )

        guard (2...8).contains(size),
              checkpoints.count >= 2,
              Set(checkpoints.keys) == Set(1...checkpoints.count) else {
            return outcome
        }

        let cellCount = size * size

        func index(of point: GridPoint) -> Int? {
            guard (0..<size).contains(point.row),
                  (0..<size).contains(point.column) else {
                return nil
            }

            return point.row * size + point.column
        }

        // Adjacency, without the edges that have walls.
        var neighbors = [[Int]](repeating: [], count: cellCount)

        for row in 0..<size {
            for column in 0..<size {
                let point = GridPoint(row: row, column: column)
                let cell = row * size + column

                for other in point.neighbors {
                    guard let otherIndex = index(of: other),
                          !walls.contains(ZipWall(point, other)) else {
                        continue
                    }

                    neighbors[cell].append(otherIndex)
                }
            }
        }

        // Checkpoint numbers by cell (0 = none).
        var checkpointAt = [Int](repeating: 0, count: cellCount)

        for (number, point) in checkpoints {
            guard let cell = index(of: point),
                  checkpointAt[cell] == 0 else {
                return outcome
            }

            checkpointAt[cell] = number
        }

        let total = checkpoints.count

        guard let start = index(of: checkpoints[1]!),
              let end = index(of: checkpoints[total]!) else {
            return outcome
        }

        let color = (0..<cellCount).map {
            (($0 / size) + ($0 % size)) & 1
        }

        func bit(_ cell: Int) -> UInt64 {
            UInt64(1) << UInt64(cell)
        }

        let fullMask: UInt64 = cellCount == 64
            ? UInt64.max
            : (UInt64(1) << UInt64(cellCount)) - 1

        var neighborMask = [UInt64](repeating: 0, count: cellCount)
        var blackMask: UInt64 = 0

        for cell in 0..<cellCount {
            for other in neighbors[cell] {
                neighborMask[cell] |= bit(other)
            }

            if color[cell] == 1 {
                blackMask |= bit(cell)
            }
        }

        // Seed the search with the route so far.
        var path: [Int] = []

        if prefix.isEmpty {
            path = [start]
        } else {
            for point in prefix {
                guard let cell = index(of: point) else {
                    return outcome
                }
                path.append(cell)
            }
        }

        var initialMask: UInt64 = 0
        var expected = 1

        for (offset, cell) in path.enumerated() {
            guard initialMask & bit(cell) == 0 else {
                return outcome
            }

            if offset > 0, !neighbors[path[offset - 1]].contains(cell) {
                return outcome
            }

            initialMask |= bit(cell)

            if checkpointAt[cell] != 0 {
                guard checkpointAt[cell] == expected else {
                    return outcome
                }

                expected += 1
            }
        }

        guard checkpointAt[path[0]] == 1 else {
            return outcome
        }

        var visitedCount = path.count
        var nodes = 0
        var hitLimit = false
        var stop = false
        var solutions: [[Int]] = []

        // Cheap necessary conditions for "a route can still finish".
        // `previous` is the cell the route just left; only its neighbors can
        // have lost a free neighbor, so only they need a degree re-check.
        // Pass nil to check every free cell.
        func isViable(current: Int, mask: UInt64, previous: Int?) -> Bool {
            let free = ~mask & fullMask
            let currentBit = bit(current)

            var toCheck = previous.map { neighborMask[$0] & free } ?? free

            while toCheck != 0 {
                let cell = toCheck.trailingZeroBitCount
                toCheck &= toCheck - 1

                let degree = (neighborMask[cell] & (free | currentBit)).nonzeroBitCount

                if cell == end {
                    if degree < 1 { return false }
                } else if degree < 2 {
                    return false
                }
            }

            // Checkerboard parity of the remaining Hamiltonian path.
            let freeBlack = (free & blackMask).nonzeroBitCount
            let unvisited = free.nonzeroBitCount

            var black = freeBlack
            var white = unvisited - freeBlack

            if color[current] == 1 { black += 1 } else { white += 1 }

            if (black + white).isMultiple(of: 2) {
                if black != white || color[current] == color[end] {
                    return false
                }
            } else {
                let majority = black > white ? 1 : 0

                if abs(black - white) != 1 ||
                    color[current] != majority ||
                    color[end] != majority {
                    return false
                }
            }

            // Every free cell must still be reachable.
            if unvisited > 0 {
                var seen = currentBit
                var frontier = currentBit

                while frontier != 0 {
                    let cell = frontier.trailingZeroBitCount
                    frontier &= frontier - 1

                    let fresh = neighborMask[cell] & free & ~seen
                    seen |= fresh
                    frontier |= fresh
                }

                if (seen & free).nonzeroBitCount != unvisited {
                    return false
                }
            }

            return true
        }

        func recurse(
            current: Int,
            mask: UInt64,
            nextCheckpoint: Int
        ) {
            if stop { return }

            if visitedCount == cellCount {
                if current == end && nextCheckpoint == total + 1 {
                    solutions.append(path)

                    if solutions.count >= maxSolutions {
                        stop = true
                    }
                }

                return
            }

            nodes += 1

            if (nodes & 511) == 0 && Task.isCancelled {
                hitLimit = true
                stop = true
                return
            }

            if nodes > max(1, nodeLimit) {
                hitLimit = true
                stop = true
                return
            }

            var candidates: [(index: Int, degree: Int, upcoming: Int)] = []

            for candidate in neighbors[current]
                where mask & bit(candidate) == 0 {

                let number = checkpointAt[candidate]

                if number != 0 && number != nextCheckpoint {
                    continue
                }

                if candidate == end && visitedCount + 1 != cellCount {
                    continue
                }

                let upcoming = number == nextCheckpoint
                    ? nextCheckpoint + 1
                    : nextCheckpoint

                let newMask = mask | bit(candidate)
                var degree = 0

                for other in neighbors[candidate]
                    where newMask & bit(other) == 0 {

                    let otherNumber = checkpointAt[other]

                    if otherNumber != 0 && otherNumber != upcoming {
                        continue
                    }

                    degree += 1
                }

                candidates.append((candidate, degree, upcoming))
            }

            // Most constrained cells first.
            candidates.sort {
                $0.degree == $1.degree
                    ? $0.index < $1.index
                    : $0.degree < $1.degree
            }

            for candidate in candidates {
                let newMask = mask | bit(candidate.index)

                path.append(candidate.index)
                visitedCount += 1

                if isViable(current: candidate.index, mask: newMask, previous: current) {
                    recurse(
                        current: candidate.index,
                        mask: newMask,
                        nextCheckpoint: candidate.upcoming
                    )
                }

                if stop { return }

                path.removeLast()
                visitedCount -= 1
            }
        }

        if let last = path.last,
           isViable(current: last, mask: initialMask, previous: nil) {
            recurse(
                current: last,
                mask: initialMask,
                nextCheckpoint: expected
            )
        }

        outcome.solutions = solutions.map { cells in
            cells.map {
                GridPoint(row: $0 / size, column: $0 % size)
            }
        }
        outcome.hitLimit = hitLimit
        outcome.nodes = nodes

        return outcome
    }
}

// MARK: - Parallel & Sequential Timed Solving

nonisolated enum ZipSolveMode: String, Sendable, Equatable {
    case parallel = "Parallel"
    case sequential = "Sequential"
}

nonisolated struct ZipSolveMetrics: Sendable, Equatable {
    let mode: ZipSolveMode
    let workerCount: Int
    let elapsedMilliseconds: Double
    let nodesExplored: Int

    var formattedDuration: String {
        if elapsedMilliseconds < 1.0 {
            return String(format: "%.2f ms", elapsedMilliseconds)
        } else if elapsedMilliseconds < 1000.0 {
            return String(format: "%.1f ms", elapsedMilliseconds)
        } else {
            return String(format: "%.2f s", elapsedMilliseconds / 1000.0)
        }
    }
}

nonisolated final class ZipBranchAccounting: @unchecked Sendable {
    private let lock = NSLock()
    private var exploredNodes = 0
    private var exhaustedBudget = false

    func record(_ result: ZipSolverResult) {
        lock.lock()
        exploredNodes += result.nodes
        exhaustedBudget = exhaustedBudget || result.hitLimit
        lock.unlock()
    }

    func snapshot() -> (nodes: Int, hitLimit: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (exploredNodes, exhaustedBudget)
    }
}

nonisolated extension ZipSolver {

    /// Solves sequentially on 1 worker and measures wall-clock time.
    static func solveSequential(
        size: Int,
        checkpoints: [Int: GridPoint],
        walls: Set<ZipWall> = [],
        nodeLimit: Int = 2_000_000
    ) throws -> (solution: [GridPoint], metrics: ZipSolveMetrics) {
        try validate(size: size, checkpoints: checkpoints)

        let start = DispatchTime.now().uptimeNanoseconds
        let result = search(
            size: size,
            checkpoints: checkpoints,
            walls: walls,
            nodeLimit: nodeLimit,
            maxSolutions: 1
        )
        let elapsedNs = DispatchTime.now().uptimeNanoseconds - start
        let elapsedMs = Double(elapsedNs) / 1_000_000.0

        guard let solution = result.solutions.first else {
            throw result.hitLimit
                ? SolverError.searchLimitReached
                : SolverError.noSolution
        }

        let metrics = ZipSolveMetrics(
            mode: .sequential,
            workerCount: 1,
            elapsedMilliseconds: elapsedMs,
            nodesExplored: result.nodes
        )
        return (solution, metrics)
    }

    /// Solves by splitting the search tree into viable independent prefixes,
    /// then racing those branches on a bounded task group.
    ///
    /// The previous implementation expanded four levels without applying the
    /// solver's connectivity/degree/parity pruning. That created a large number
    /// of doomed branches and paid task scheduling costs before useful work
    /// began. Each candidate prefix is now checked by the same viability logic
    /// used by the main DFS before it enters the frontier.
    static func solveParallel(
        size: Int,
        checkpoints: [Int: GridPoint],
        walls: Set<ZipWall> = [],
        workerCount: Int = ZipWorkerPool.workerCount,
        nodeLimit: Int = 2_000_000
    ) async throws -> (solution: [GridPoint], metrics: ZipSolveMetrics) {
        try validate(size: size, checkpoints: checkpoints)

        let start = DispatchTime.now().uptimeNanoseconds
        let workers = max(1, workerCount)

        // Most generated boards are intentionally well constrained and finish
        // in a few hundred DFS nodes. For those, task creation and frontier
        // construction cost more than the search itself. Probe a small prefix
        // of the sequential search first; only fan out when it demonstrably
        // needs more work. The probe is included in the reported wall time.
        let probeLimit = min(max(1, nodeLimit), min(2_000, max(256, nodeLimit / 1_000)))
        let probe = search(
            size: size,
            checkpoints: checkpoints,
            walls: walls,
            nodeLimit: probeLimit,
            maxSolutions: 1
        )

        if let solution = probe.solutions.first {
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            return (solution, ZipSolveMetrics(
                mode: .sequential,
                workerCount: 1,
                elapsedMilliseconds: elapsed,
                nodesExplored: probe.nodes
            ))
        }

        if !probe.hitLimit {
            throw SolverError.noSolution
        }

        let targetBranches = max(workers * 6, 18)

        guard let startPoint = checkpoints[1] else {
            throw SolverError.noSolution
        }

        let cellCount = size * size
        var frontier: [[GridPoint]] = [[startPoint]]
        var expansionNodes = 0

        // Build a balanced frontier. A tiny bounded search validates each
        // prefix; hitLimit means "still viable", not "unsolvable".
        for _ in 0..<min(8, cellCount - 1) {
            if frontier.count >= targetBranches || frontier.isEmpty { break }

            var nextFrontier: [[GridPoint]] = []
            nextFrontier.reserveCapacity(min(targetBranches * 3, frontier.count * 3))

            for prefix in frontier {
                if Task.isCancelled { throw CancellationError() }
                guard let last = prefix.last else { continue }
                let visited = Set(prefix)
                let nextExpected = (prefix.compactMap { point in
                    checkpoints.first(where: { $0.value == point })?.key
                }.max() ?? 0) + 1

                for neighbor in last.neighbors where neighbor.isWithin(boardSize: size) {
                    if Task.isCancelled { throw CancellationError() }
                    if visited.contains(neighbor) { continue }
                    if walls.contains(ZipWall(last, neighbor)) { continue }

                    if let checkpoint = checkpoints.first(where: { $0.value == neighbor })?.key,
                       checkpoint != nextExpected {
                        continue
                    }

                    expansionNodes += 1
                    let candidate = prefix + [neighbor]

                    let viability = search(
                        size: size,
                        checkpoints: checkpoints,
                        walls: walls,
                        prefix: candidate,
                        nodeLimit: 1,
                        maxSolutions: 1
                    )

                    if let solution = viability.solutions.first {
                        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                        return (solution, ZipSolveMetrics(
                            mode: .parallel,
                            workerCount: workers,
                            elapsedMilliseconds: elapsed,
                            nodesExplored: expansionNodes + viability.nodes
                        ))
                    }

                    if viability.hitLimit {
                        nextFrontier.append(candidate)
                    }
                }
            }

            frontier = nextFrontier
        }

        guard !frontier.isEmpty else {
            throw SolverError.noSolution
        }

        // Keep the total nominal search budget bounded. Small boards often
        // have too little independent work to amortize parallel scheduling;
        // in that case the sequential solver is both faster and more honest.
        if frontier.count < 2 {
            let fallback = try solveSequential(
                size: size,
                checkpoints: checkpoints,
                walls: walls,
                nodeLimit: nodeLimit
            )
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            return (fallback.solution, ZipSolveMetrics(
                mode: .sequential,
                workerCount: 1,
                elapsedMilliseconds: elapsed,
                nodesExplored: probe.nodes + expansionNodes + fallback.metrics.nodesExplored
            ))
        }

        let perBranchLimit = max(25_000, nodeLimit / max(1, frontier.count))

        struct BranchOutcome: Sendable {
            let solution: [GridPoint]
            let nodes: Int
        }

        let accounting = ZipBranchAccounting()
        let found = await ZipWorkerPool.raceFirstSuccess(
            frontier,
            maxWorkers: workers
        ) { branch -> BranchOutcome? in
            let result = search(
                size: size,
                checkpoints: checkpoints,
                walls: walls,
                prefix: branch,
                nodeLimit: perBranchLimit,
                maxSolutions: 1
            )
            accounting.record(result)

            guard let solution = result.solutions.first else { return nil }
            return BranchOutcome(solution: solution, nodes: result.nodes)
        }

        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000

        let branchTotals = accounting.snapshot()

        guard let found else {
            // Distinguish a proven dead end from branches that stopped at
            // their individual node budget.
            throw branchTotals.hitLimit
                ? SolverError.searchLimitReached
                : SolverError.noSolution
        }

        return (found.solution, ZipSolveMetrics(
            mode: .parallel,
            workerCount: workers,
            elapsedMilliseconds: elapsed,
            nodesExplored: probe.nodes + expansionNodes + branchTotals.nodes
        ))
    }
}

// MARK: - Hints

nonisolated struct ZipHint: Sendable, Equatable {

    nonisolated enum Kind: Sendable, Equatable {
        /// Shows the next few steps of a route that can still be finished.
        case next
        /// The route can't be finished; the player should rewind.
        case rewind
        /// The player hasn't started yet.
        case start
    }

    var kind: Kind

    /// The ghost route to display (starting at the route's current end).
    var cells: [GridPoint]

    var message: String

    /// For `.rewind`: how many cells of the route to keep.
    var rewindLength: Int?

    /// A cell to highlight with a ring.
    var target: GridPoint?
}

nonisolated enum ZipHintEngine {

    /// How many upcoming steps a hint reveals.
    static let lookahead = 3

    static func makeHint(
        puzzle: ZipPuzzle,
        path: [GridPoint]
    ) -> ZipHint {

        guard let head = path.last else {
            let start = puzzle.checkpoints[1] ?? puzzle.solution[0]

            return ZipHint(
                kind: .start,
                cells: [start],
                message: "Start on checkpoint 1.",
                rewindLength: nil,
                target: start
            )
        }

        // 1. The player is still on the intended solution.
        if path.count <= puzzle.solution.count,
           Array(puzzle.solution.prefix(path.count)) == path {
            return nextHint(
                head: head,
                upcoming: Array(puzzle.solution.dropFirst(path.count)),
                puzzle: puzzle
            )
        }

        // 2. A different route – can it still be completed?
        let attempt = ZipSolver.search(
            size: puzzle.size,
            checkpoints: puzzle.checkpoints,
            walls: puzzle.walls,
            prefix: path,
            nodeLimit: 45_000,
            maxSolutions: 1
        )

        if let solution = attempt.solutions.first {
            return nextHint(
                head: head,
                upcoming: Array(solution.dropFirst(path.count)),
                puzzle: puzzle
            )
        }

        // 3. Dead end: find the longest part of the route that can still
        // be finished. Viability only ever gets worse as the route grows,
        // so a binary search is enough.
        var keep: Int

        if attempt.hitLimit {
            keep = commonPrefixLength(path, puzzle.solution)
        } else {
            var low = 0
            var high = path.count
            var undecided = false

            while high - low > 1 {
                if Task.isCancelled {
                    undecided = true
                    break
                }
                let middle = (low + high) / 2

                let check = ZipSolver.search(
                    size: puzzle.size,
                    checkpoints: puzzle.checkpoints,
                    walls: puzzle.walls,
                    prefix: Array(path.prefix(middle)),
                    nodeLimit: 25_000,
                    maxSolutions: 1
                )

                if !check.solutions.isEmpty {
                    low = middle
                } else if check.hitLimit {
                    undecided = true
                    break
                } else {
                    high = middle
                }
            }

            keep = undecided
                ? commonPrefixLength(path, puzzle.solution)
                : low
        }

        keep = min(max(keep, 0), path.count - 1)

        if keep == 0 {
            return ZipHint(
                kind: .rewind,
                cells: [],
                message: "This route can't be finished. Start over from checkpoint 1.",
                rewindLength: 0,
                target: path.first
            )
        }

        let target = path[keep - 1]

        return ZipHint(
            kind: .rewind,
            cells: [],
            message: "This route can't be finished. Rewind to the highlighted cell.",
            rewindLength: keep,
            target: target
        )
    }

    private static func nextHint(
        head: GridPoint,
        upcoming: [GridPoint],
        puzzle: ZipPuzzle
    ) -> ZipHint {

        let steps = Array(upcoming.prefix(lookahead))

        let message: String

        if let number = steps.compactMap({ puzzle.number(at: $0) }).first {
            message = "Next up: checkpoint \(number)."
        } else {
            message = "Follow the glowing dots."
        }

        return ZipHint(
            kind: .next,
            cells: [head] + steps,
            message: message,
            rewindLength: nil,
            target: nil
        )
    }

    private static func commonPrefixLength(
        _ first: [GridPoint],
        _ second: [GridPoint]
    ) -> Int {
        var length = 0

        while length < first.count,
              length < second.count,
              first[length] == second[length] {
            length += 1
        }

        return length
    }
}

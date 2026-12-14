//
//  ZipPuzzle.swift
//  Zipline
//

import Foundation

// MARK: - Grid

nonisolated struct GridPoint: Hashable, Codable, Sendable {
    let row: Int
    let column: Int

    var neighbors: [GridPoint] {
        [
            GridPoint(row: row - 1, column: column),
            GridPoint(row: row + 1, column: column),
            GridPoint(row: row, column: column - 1),
            GridPoint(row: row, column: column + 1)
        ]
    }

    func isAdjacent(to other: GridPoint) -> Bool {
        abs(row - other.row) + abs(column - other.column) == 1
    }

    func isWithin(boardSize: Int) -> Bool {
        (0..<boardSize).contains(row) && (0..<boardSize).contains(column)
    }
}

// MARK: - Walls

nonisolated struct ZipWall: Hashable, Codable, Sendable {
    let first: GridPoint
    let second: GridPoint

    init(_ a: GridPoint, _ b: GridPoint) {
        if a.row < b.row ||
            (a.row == b.row && a.column <= b.column) {
            first = a
            second = b
        } else {
            first = b
            second = a
        }
    }

    func isWithin(boardSize: Int) -> Bool {
        first.isWithin(boardSize: boardSize) && second.isWithin(boardSize: boardSize)
    }
}

// MARK: - Difficulty

nonisolated enum ZipDifficulty: String, CaseIterable, Codable, Sendable {
    case easy = "Easy"
    case medium = "Medium"
    case hard = "Hard"

    /// More checkpoints means a more guided route (easier);
    /// fewer checkpoints leave more room to go wrong (harder).
    func checkpointCount(for size: Int) -> Int {
        switch self {
        case .easy: max(2, size + 3)
        case .medium: max(2, size + 1)
        case .hard: max(4, size - 1)
        }
    }

    /// Walls placed up-front; extra walls may be added when needed for uniqueness.
    func wallCount(for size: Int) -> Int {
        switch self {
        case .easy: max(2, size / 2)
        case .medium: size
        case .hard: size + size / 2
        }
    }
}

// MARK: - Puzzle

nonisolated struct ZipPuzzle: Equatable, Sendable {
    let size: Int
    let checkpoints: [Int: GridPoint]
    let solution: [GridPoint]
    let walls: Set<ZipWall>
    let seed: UInt64

    /// `nil` for boards entered manually or scanned from an image.
    let difficulty: ZipDifficulty?

    private let checkpointNumbers: [GridPoint: Int]

    init(
        size: Int,
        checkpoints: [Int: GridPoint],
        solution: [GridPoint],
        walls: Set<ZipWall> = [],
        seed: UInt64,
        difficulty: ZipDifficulty? = nil
    ) {
        self.size = size
        self.checkpoints = checkpoints
        self.solution = solution
        self.walls = walls
        self.seed = seed
        self.difficulty = difficulty

        self.checkpointNumbers = Dictionary(
            uniqueKeysWithValues: checkpoints.map { ($0.value, $0.key) }
        )
    }

    var cellCount: Int {
        size * size
    }

    func number(at point: GridPoint) -> Int? {
        checkpointNumbers[point]
    }

    func contains(_ point: GridPoint) -> Bool {
        point.isWithin(boardSize: size)
    }

    func hasWall(between a: GridPoint, and b: GridPoint) -> Bool {
        walls.contains(ZipWall(a, b))
    }
}

// MARK: - Seeded Random Generator

nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15

        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB

        return value ^ (value >> 31)
    }

    /// Small, explicitly specified sampling helpers keep seeded boards stable
    /// across supported Swift runtimes instead of relying on stdlib random APIs.
    mutating func integer(in range: ClosedRange<Int>) -> Int {
        let width = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(next() % width)
    }

    mutating func boolean() -> Bool {
        next() & 1 == 0
    }
}

// MARK: - Puzzle Generation

extension ZipPuzzle {

    nonisolated static func generate(
        size: Int = 6,
        difficulty: ZipDifficulty = .medium,
        seed: UInt64 = UInt64.random(in: 1...UInt64.max),
        wallsEnabled: Bool = true,
        deterministicBudget: Bool = false
    ) -> ZipPuzzle {

        let boardSize = min(max(size, 4), 8)
        let cellCount = boardSize * boardSize
        var generator = SeededGenerator(seed: seed)

        let route = makeRandomHamiltonianPath(
            size: boardSize,
            using: &generator
        )

        let checkpointCount = min(
            max(2, difficulty.checkpointCount(for: boardSize)),
            cellCount
        )

        var checkpointIndices = chooseCheckpointIndices(
            count: checkpointCount,
            routeLength: cellCount,
            using: &generator
        )

        func checkpoints(for indices: Set<Int>) -> [Int: GridPoint] {
            var result: [Int: GridPoint] = [:]
            for (offset, routeIndex) in indices.sorted().enumerated() {
                result[offset + 1] = route[routeIndex]
            }
            return result
        }

        let routeEdges = Set(
            zip(route, route.dropFirst()).map { ZipWall($0.0, $0.1) }
        )

        var candidates: [ZipWall] = []

        for row in 0..<boardSize {
            for column in 0..<boardSize {
                let point = GridPoint(row: row, column: column)

                if column + 1 < boardSize {
                    let wall = ZipWall(point, GridPoint(row: row, column: column + 1))
                    if !routeEdges.contains(wall) {
                        candidates.append(wall)
                    }
                }

                if row + 1 < boardSize {
                    let wall = ZipWall(point, GridPoint(row: row + 1, column: column))
                    if !routeEdges.contains(wall) {
                        candidates.append(wall)
                    }
                }
            }
        }

        for index in candidates.indices.reversed() {
            let other = generator.integer(in: 0...index)
            candidates.swapAt(index, other)
        }

        var walls: Set<ZipWall> = wallsEnabled
            ? Set(candidates.prefix(min(difficulty.wallCount(for: boardSize), candidates.count)))
            : []

        let timeBudget: UInt64 = wallsEnabled ? 1_200_000_000 : 700_000_000
        let deadline = deterministicBudget
            ? nil
            : DispatchTime.now().uptimeNanoseconds + timeBudget
        var remainingNodes = wallsEnabled ? 400_000 : 150_000
        let maximumExtraCheckpoints = cellCount / 4
        var extraCheckpoints = 0

        for _ in 0..<120 {
            guard remainingNodes > 0,
                  deadline.map({ DispatchTime.now().uptimeNanoseconds < $0 }) ?? true else {
                break
            }

            let attempt = ZipSolver.search(
                size: boardSize,
                checkpoints: checkpoints(for: checkpointIndices),
                walls: walls,
                nodeLimit: min(60_000, remainingNodes),
                maxSolutions: 2
            )

            remainingNodes -= max(attempt.nodes, 1)

            if attempt.hitLimit { break }

            guard let alternative = attempt.solutions.first(where: { $0 != route }) else {
                break
            }

            if wallsEnabled {
                let usable = zip(alternative, alternative.dropFirst())
                    .map { ZipWall($0.0, $0.1) }
                    .filter { !routeEdges.contains($0) && !walls.contains($0) }

                guard let wall = usable.isEmpty ? nil : usable[generator.integer(in: 0...(usable.count - 1))] else {
                    break
                }

                walls.insert(wall)
            } else {
                guard extraCheckpoints < maximumExtraCheckpoints else {
                    break
                }

                let differing = alternative.indices.filter {
                    alternative[$0] != route[$0] && !checkpointIndices.contains($0)
                }

                guard let index = differing.first else { break }

                checkpointIndices.insert(index)
                extraCheckpoints += 1
            }
        }

        return ZipPuzzle(
            size: boardSize,
            checkpoints: checkpoints(for: checkpointIndices),
            solution: route,
            walls: walls,
            seed: seed,
            difficulty: difficulty
        )
    }

    private nonisolated static func chooseCheckpointIndices(
        count: Int,
        routeLength: Int,
        using generator: inout SeededGenerator
    ) -> Set<Int> {
        var indices: Set<Int> = [0, routeLength - 1]
        let slices = count - 2

        guard slices > 0 else { return indices }

        for slice in 0..<slices {
            let lower = 1 + (routeLength - 2) * slice / slices
            let upper = max(lower, 1 + (routeLength - 2) * (slice + 1) / slices - 1)
            indices.insert(generator.integer(in: lower...upper))
        }

        return indices
    }

    private nonisolated static func makeRandomHamiltonianPath(
        size: Int,
        using generator: inout SeededGenerator
    ) -> [GridPoint] {
        let cellCount = size * size
        var path: [Int] = []
        path.reserveCapacity(cellCount)

        for row in 0..<size {
            let columns = row.isMultiple(of: 2)
                ? Array(0..<size)
                : Array((0..<size).reversed())

            for column in columns {
                path.append(row * size + column)
            }
        }

        var position = [Int](repeating: 0, count: cellCount)
        for (index, cell) in path.enumerated() {
            position[cell] = index
        }

        func neighbors(of cell: Int) -> [Int] {
            let row = cell / size
            let column = cell % size
            var result: [Int] = []

            if row > 0 { result.append(cell - size) }
            if row + 1 < size { result.append(cell + size) }
            if column > 0 { result.append(cell - 1) }
            if column + 1 < size { result.append(cell + 1) }

            return result
        }

        for _ in 0..<(cellCount * 60) {
            if generator.boolean() {
                let options = neighbors(of: path[0])
                let target = options[generator.integer(in: 0...(options.count - 1))]
                let index = position[target]
                guard index > 1 else { continue }

                path[0..<index].reverse()
                for offset in 0..<index {
                    position[path[offset]] = offset
                }
            } else {
                let options = neighbors(of: path[cellCount - 1])
                let target = options[generator.integer(in: 0...(options.count - 1))]
                let index = position[target]
                guard index < cellCount - 2 else { continue }

                path[(index + 1)..<cellCount].reverse()
                for offset in (index + 1)..<cellCount {
                    position[path[offset]] = offset
                }
            }
        }

        return path.map { GridPoint(row: $0 / size, column: $0 % size) }
    }
}

// MARK: - Gameplay

nonisolated enum MoveResult: Equatable, Sendable {
    case accepted
    case backtracked
    case rejected
    case completed
}

nonisolated struct ZipGame: Sendable {

    private(set) var puzzle: ZipPuzzle
    private(set) var path: [GridPoint] = []
    private var visitedCells: Set<GridPoint> = []
    private(set) var isComplete = false

    init(puzzle: ZipPuzzle) {
        self.puzzle = puzzle
    }

    var progress: Double {
        Double(path.count) / Double(puzzle.cellCount)
    }

    var nextCheckpoint: Int {
        (path.compactMap { puzzle.number(at: $0) }.max() ?? 0) + 1
    }

    func isVisited(_ point: GridPoint) -> Bool {
        visitedCells.contains(point)
    }

    @discardableResult
    mutating func move(to point: GridPoint) -> MoveResult {
        guard !isComplete, puzzle.contains(point) else {
            return .rejected
        }

        if path.count > 1, path[path.count - 2] == point {
            let removed = path.removeLast()
            visitedCells.remove(removed)
            return .backtracked
        }

        // Match Android's corner-cut gesture: moving diagonally onto the
        // cell two steps behind rewinds the last two cells.
        if path.count > 2,
           path[path.count - 3] == point,
           let last = path.last,
           abs(last.row - point.row) == 1,
           abs(last.column - point.column) == 1 {
            let removedLast = path.removeLast()
            visitedCells.remove(removedLast)
            let removedPrevious = path.removeLast()
            visitedCells.remove(removedPrevious)
            return .backtracked
        }

        guard let last = path.last else {
            guard puzzle.number(at: point) == 1 else {
                return .rejected
            }

            path = [point]
            visitedCells = [point]
            return .accepted
        }

        guard last.isAdjacent(to: point),
              !visitedCells.contains(point),
              !puzzle.hasWall(between: last, and: point) else {
            return .rejected
        }

        let number = puzzle.number(at: point)
        let finalCheckpoint = puzzle.checkpoints.count
        let completesBoard = path.count + 1 == puzzle.cellCount

        // The last checkpoint is only enterable when it fills the final cell.
        // Conversely, the final cell must be the last numbered checkpoint.
        if number == finalCheckpoint && !completesBoard {
            return .rejected
        }
        if completesBoard && number != finalCheckpoint {
            return .rejected
        }
        if let number, number != nextCheckpoint {
            return .rejected
        }

        path.append(point)
        visitedCells.insert(point)

        if path.count == puzzle.cellCount {
            guard puzzle.number(at: point) == puzzle.checkpoints.count else {
                path.removeLast()
                visitedCells.remove(point)
                return .rejected
            }

            isComplete = true
            return .completed
        }

        return .accepted
    }

    mutating func undo() {
        guard !path.isEmpty, !isComplete else { return }
        let removed = path.removeLast()
        visitedCells.remove(removed)
    }

    mutating func truncate(toLength length: Int) {
        guard !isComplete, length >= 0, length < path.count else { return }
        path = Array(path.prefix(length))
        visitedCells = Set(path)
    }

    @discardableResult
    mutating func rewind(to point: GridPoint) -> Bool {
        guard !isComplete,
              let index = path.firstIndex(of: point),
              index < path.count - 1 else {
            return false
        }

        truncate(toLength: index + 1)
        return true
    }

    mutating func reset() {
        path.removeAll()
        visitedCells.removeAll()
        isComplete = false
    }
}

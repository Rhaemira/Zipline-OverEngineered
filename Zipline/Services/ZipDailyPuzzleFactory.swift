//
//  ZipDailyPuzzleFactory.swift
//  Zipline
//
//  Pure deterministic daily-puzzle identity and generation.
//

import Foundation

struct ZipDailyChallenge: Identifiable, Sendable {
    let dateKey: String
    let date: Date
    let puzzle: ZipPuzzle

    var id: String { dateKey }

    var number: Int {
        // Stable, human-readable ordinal from the launch of the daily series.
        ZipDailyCalendar.puzzleNumber(for: date)
    }
}



struct ZipDailyPuzzleSnapshot: Codable, Sendable {
    let size: Int
    let checkpoints: [Int: GridPoint]
    let solution: [GridPoint]
    let walls: [ZipWall]
    let seed: UInt64
    let difficulty: ZipDifficulty?

    init(puzzle: ZipPuzzle) {
        size = puzzle.size
        checkpoints = puzzle.checkpoints
        solution = puzzle.solution
        walls = puzzle.walls.sorted {
            if $0.first.row != $1.first.row { return $0.first.row < $1.first.row }
            if $0.first.column != $1.first.column { return $0.first.column < $1.first.column }
            if $0.second.row != $1.second.row { return $0.second.row < $1.second.row }
            return $0.second.column < $1.second.column
        }
        seed = puzzle.seed
        difficulty = puzzle.difficulty
    }

    var puzzle: ZipPuzzle {
        ZipPuzzle(
            size: size,
            checkpoints: checkpoints,
            solution: solution,
            walls: Set(walls),
            seed: seed,
            difficulty: difficulty
        )
    }
}

enum ZipDailyPuzzleFactory {
    static let generatorVersion = 1

    static var calendar: Calendar { ZipDailyCalendar.calendar }

    static func dateKey(for date: Date) -> String {
        ZipDailyCalendar.dateKey(for: date)
    }

    static func date(from key: String) -> Date? {
        ZipDailyCalendar.date(from: key)
    }

    static func makeChallenge(for date: Date) -> ZipDailyChallenge {
        let key = dateKey(for: date)
        let seed = stableSeed(for: "v\(generatorVersion)|\(key)")
        let size = ZipDailyCalendar.boardSize(for: date)
        let difficulty = ZipDifficulty(rawValue: ZipDailyCalendar.difficulty(for: date)) ?? .medium
        let puzzle = ZipPuzzle.generate(
            size: size,
            difficulty: difficulty,
            seed: seed,
            wallsEnabled: true,
            deterministicBudget: true
        )
        return ZipDailyChallenge(dateKey: key, date: date, puzzle: puzzle)
    }

    private static func stableSeed(for value: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return hash == 0 ? 1 : hash
    }
}

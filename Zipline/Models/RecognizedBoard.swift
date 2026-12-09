//
//  RecognizedBoard.swift
//  Zipline
//
//  Created by Amirali Yazdani on 11/18/26.
//

import Foundation

nonisolated struct RecognizedBoard: Sendable, Identifiable, Hashable {
    let id: UUID
    let size: Int
    let checkpoints: [Int: GridPoint]
    let walls: Set<ZipWall>

    /// Things the player should double-check in the editor.
    let notes: [String]

    init(
        id: UUID = UUID(),
        size: Int,
        checkpoints: [Int: GridPoint],
        walls: Set<ZipWall> = [],
        notes: [String] = []
    ) {
        self.id = id
        self.size = size
        self.checkpoints = checkpoints
        self.walls = walls
        self.notes = notes
    }

    static func == (lhs: RecognizedBoard, rhs: RecognizedBoard) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

//
//  ZipBoardEditorView.swift
//  Zipline
//

import Foundation
import SwiftUI
import UIKit

struct ZipBoardEditorView: View {

    private enum Mode: String, CaseIterable, Identifiable {
        case numbers = "Numbers"
        case walls = "Walls"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var settings: ZipSettings

    @State private var size: Int
    @State private var checkpoints: [Int: GridPoint]
    @State private var walls: Set<ZipWall>
    @State private var mode: Mode = .numbers

    @State private var isSolving = false
    @State private var errorMessage: String?
    @State private var confirmClearAll = false
    @State private var tapCount = 0

    private let notes: [String]
    private let showsCancel: Bool
    private let onCreate: (ZipPuzzle) -> Void

    init(
        initialSize: Int = 6,
        initialCheckpoints: [Int: GridPoint] = [:],
        initialWalls: Set<ZipWall> = [],
        notes: [String] = [],
        showsCancel: Bool = false,
        onCreate: @escaping (ZipPuzzle) -> Void
    ) {
        _size = State(initialValue: min(max(initialSize, 4), 8))
        _checkpoints = State(initialValue: initialCheckpoints)
        _walls = State(initialValue: initialWalls)

        self.notes = notes
        self.showsCancel = showsCancel
        self.onCreate = onCreate
    }

    // MARK: Derived

    private var palette: ZipPalette {
        ZipPalette(accent: settings.accent, scheme: colorScheme)
    }

    private var nextNumber: Int {
        var candidate = 1
        while checkpoints[candidate] != nil {
            candidate += 1
        }
        return candidate
    }

    private var missingNumbers: [Int] {
        guard let highest = checkpoints.keys.max() else { return [] }
        return (1...highest).filter { checkpoints[$0] == nil }
    }

    private var canSolve: Bool {
        !isSolving && checkpoints.count >= 2 && missingNumbers.isEmpty
    }

    private var statusMessage: String? {
        if !missingNumbers.isEmpty {
            let list = missingNumbers.map(String.init).joined(separator: ", ")
            return "Checkpoint \(list) is missing. Tap a cell to place it."
        }

        if checkpoints.count < 2 {
            return "Place at least two numbered checkpoints."
        }

        return nil
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !notes.isEmpty {
                    notesCard
                }

                // Compact single-row control bar: Mode + Grid Size
                HStack(spacing: 12) {
                    Picker("Editing", selection: $mode) {
                        ForEach(Mode.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                    Menu {
                        ForEach(4...8, id: \.self) { value in
                            Button {
                                size = value
                            } label: {
                                if value == size {
                                    Label("\(value) × \(value)", systemImage: "checkmark")
                                } else {
                                    Text("\(value) × \(value)")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(size)×\(size)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                }

                Text(
                    mode == .numbers
                    ? "Tap cells to place #\(nextNumber), or tap a number to remove it."
                    : "Tap between two cells to toggle a wall."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

                boardCanvas

                summary

                solveButton
            }
            .padding(16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Board Editor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCancel {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        removeLastNumber()
                    } label: {
                        Label("Remove last number", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(checkpoints.isEmpty)

                    Button(role: .destructive) {
                        walls.removeAll()
                    } label: {
                        Label("Clear walls", systemImage: "rectangle.split.2x1")
                    }
                    .disabled(walls.isEmpty)

                    Button(role: .destructive) {
                        confirmClearAll = true
                    } label: {
                        Label("Clear everything", systemImage: "trash")
                    }
                    .disabled(checkpoints.isEmpty && walls.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(isSolving)
            }
        }
        .confirmationDialog(
            "Clear the entire board?",
            isPresented: $confirmClearAll,
            titleVisibility: .visible
        ) {
            Button("Clear everything", role: .destructive) {
                checkpoints.removeAll()
                walls.removeAll()
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Couldn't solve this board",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .onChange(of: size) { _, newSize in
            // Preserve in-bounds checkpoints and walls instead of wiping the board.
            checkpoints = checkpoints.filter { $0.value.isWithin(boardSize: newSize) }
            walls = walls.filter { $0.isWithin(boardSize: newSize) }
        }
        .sensoryFeedback(trigger: tapCount) { _, _ in
            settings.hapticsEnabled ? .selection : nil
        }
    }

    // MARK: Sections

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { note in
                Label(note, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var boardCanvas: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let side = min(geometry.size.width, geometry.size.height)

                    Canvas { context, canvasSize in
                        var drawing = ZipBoardDrawing(
                            size: size,
                            walls: walls,
                            checkpoints: checkpoints,
                            palette: palette
                        )

                        drawing.allMarkersFilled = true
                        drawing.showsEdgeHandles = mode == .walls

                        drawing.draw(&context, canvasSize: canvasSize)
                    }
                    .frame(width: side, height: side)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture().onEnded { value in
                            handleTap(at: value.location, side: side)
                        }
                    )
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Board editor")
            .accessibilityHint(
                mode == .numbers
                ? "Tap a cell to place or remove a checkpoint"
                : "Tap between two cells to place or remove a wall"
            )
    }

    private var summary: some View {
        VStack(spacing: 8) {
            HStack {
                metric("Checkpoints", value: "\(checkpoints.count)", alignment: .leading)
                Spacer()
                metric("Walls", value: "\(walls.count)", alignment: .center)
                Spacer()
                metric("Next", value: "#\(nextNumber)", alignment: .trailing)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 4)
    }

    private func metric(_ label: String, value: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
        }
    }

    private var solveButton: some View {
        Button {
            solveBoard()
        } label: {
            HStack {
                if isSolving {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "sparkles")
                }

                Text(isSolving ? "Solving…" : "Solve and Play")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!canSolve)
    }

    // MARK: Editing

    private func handleTap(at location: CGPoint, side: CGFloat) {
        guard !isSolving else { return }

        switch mode {
        case .numbers:
            guard let point = cell(at: location, side: side) else { return }
            toggleCheckpoint(at: point)

        case .walls:
            guard let wall = edge(at: location, side: side) else { return }

            if walls.contains(wall) {
                walls.remove(wall)
            } else {
                walls.insert(wall)
            }

            tapCount += 1
        }
    }

    private func toggleCheckpoint(at point: GridPoint) {
        if let existing = checkpoints.first(where: { $0.value == point })?.key {
            checkpoints.removeValue(forKey: existing)
        } else {
            checkpoints[nextNumber] = point
        }

        tapCount += 1
    }

    private func removeLastNumber() {
        guard let highest = checkpoints.keys.max() else { return }
        checkpoints.removeValue(forKey: highest)
    }

    private func cell(at location: CGPoint, side: CGFloat) -> GridPoint? {
        guard location.x >= 0, location.y >= 0,
              location.x < side, location.y < side else {
            return nil
        }

        let cellSize = side / CGFloat(size)

        return GridPoint(
            row: min(Int(location.y / cellSize), size - 1),
            column: min(Int(location.x / cellSize), size - 1)
        )
    }

    private func edge(at location: CGPoint, side: CGFloat) -> ZipWall? {
        let cellSize = side / CGFloat(size)
        let u = location.x / cellSize
        let v = location.y / cellSize

        guard u >= 0, v >= 0, u < CGFloat(size), v < CGFloat(size) else {
            return nil
        }

        let nearestColumn = u.rounded()
        let nearestRow = v.rounded()

        var bestDistance = CGFloat.greatestFiniteMagnitude
        var bestWall: ZipWall?

        if nearestColumn >= 1, nearestColumn <= CGFloat(size - 1) {
            let row = min(Int(v), size - 1)
            let column = Int(nearestColumn)

            bestDistance = abs(u - nearestColumn)
            bestWall = ZipWall(
                GridPoint(row: row, column: column - 1),
                GridPoint(row: row, column: column)
            )
        }

        if nearestRow >= 1, nearestRow <= CGFloat(size - 1) {
            let distance = abs(v - nearestRow)

            if distance < bestDistance {
                let column = min(Int(u), size - 1)
                let row = Int(nearestRow)

                bestDistance = distance
                bestWall = ZipWall(
                    GridPoint(row: row - 1, column: column),
                    GridPoint(row: row, column: column)
                )
            }
        }

        guard bestDistance < 0.32 else { return nil }

        return bestWall
    }

    // MARK: Solving

    private func solveBoard() {
        guard canSolve else { return }

        isSolving = true

        let selectedSize = size
        let selectedCheckpoints = checkpoints
        let selectedWalls = walls

        Task {
            do {
                let route = try await Task.detached(priority: .userInitiated) {
                    try ZipSolver.solve(
                        size: selectedSize,
                        checkpoints: selectedCheckpoints,
                        walls: selectedWalls
                    )
                }.value

                let puzzle = ZipPuzzle(
                    size: selectedSize,
                    checkpoints: selectedCheckpoints,
                    solution: route,
                    walls: selectedWalls,
                    seed: UInt64.random(in: 1...UInt64.max)
                )

                onCreate(puzzle)
            } catch {
                errorMessage = error.localizedDescription
            }

            isSolving = false
        }
    }
}

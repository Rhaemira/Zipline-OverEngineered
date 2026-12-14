//
//  ZipBoardView.swift
//  Zipline
//

import Foundation
import SwiftUI

struct ZipBoardView: View {

    @Bindable var model: ZipGameModel

    @EnvironmentObject private var settings: ZipSettings
    @Environment(\.colorScheme) private var colorScheme

    @State private var lastLocation: CGPoint?
    @State private var lastCell: GridPoint?

    private var palette: ZipPalette {
        ZipPalette(accent: settings.accent, scheme: colorScheme)
    }

    private var isAnimating: Bool {
        if model.isShowingSolution {
            return model.workerTraceStartedAt != nil &&
                model.solutionSpeed != .instant
        }
        return !model.isComplete && !model.isPaused && !model.isGenerating
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { board }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.09 : 0.52),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.075),
                radius: 22,
                x: 0,
                y: 12
            )
            .sensoryFeedback(trigger: model.game.path.count) { old, new in
                guard settings.hapticsEnabled, old != new else { return nil }
                return .selection
            }
            .sensoryFeedback(trigger: model.rejectionCount) { _, _ in
                settings.hapticsEnabled ? .impact(weight: .light) : nil
            }
            .sensoryFeedback(trigger: model.isComplete) { _, isComplete in
                settings.hapticsEnabled && isComplete ? .success : nil
            }
    }

    // MARK: - Board

    private var board: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)

            ZStack {
                TimelineView(
                    .animation(minimumInterval: 1.0 / 30.0, paused: !isAnimating)
                ) { timeline in
                    Canvas { context, canvasSize in
                        var drawing = ZipBoardDrawing(
                            size: model.puzzle.size,
                            walls: model.puzzle.walls,
                            checkpoints: model.puzzle.checkpoints,
                            palette: palette
                        )

                        drawing.route = model.displayedRoute
                        drawing.workerTraces = model.isShowingSolution
                            ? (model.solveMetrics?.workerTraces ?? [])
                            : []
                        drawing.workerTraceStart = model.workerTraceStartedAt?.timeIntervalSinceReferenceDate
                        drawing.rainbow = model.isShowingSolution

                        let solutionRoute = model.displayedRoute
                        let workerTraces = drawing.workerTraces
                        if model.isShowingSolution,
                           let startedAt = model.workerTraceStartedAt,
                           model.solutionSpeed != .instant {
                            let elapsed = max(0, timeline.date.timeIntervalSince(startedAt))
                            let step = Double(model.solutionSpeed.stepNanoseconds)
                            let cellsPerSecond = step > 0 ? 1_000_000_000 / step : 0
                            let maxFrames = workerTraces.map { $0.frames.count }.max() ?? 0
                            let hasWorkerTraces = maxFrames > 0
                            let raceDuration = hasWorkerTraces
                                ? Double(max(2, maxFrames)) / max(0.001, cellsPerSecond * 1.15)
                                : 0
                            let revealDuration = hasWorkerTraces ? 1.0 / 2.4 : 0
                            drawing.workerRaceProgress = hasWorkerTraces
                                ? min(1, elapsed / max(0.001, raceDuration))
                                : 1
                            drawing.workerRevealBlend = hasWorkerTraces
                                ? min(1, max(0, elapsed - raceDuration) / max(0.001, revealDuration))
                                : 1
                            drawing.routeProgress = hasWorkerTraces
                                ? Double(solutionRoute.count)
                                : min(
                                    Double(solutionRoute.count),
                                    1 + max(0, elapsed - raceDuration) * cellsPerSecond
                                )
                        } else {
                            drawing.workerRaceProgress = 1
                            drawing.workerRevealBlend = 1
                            drawing.routeProgress = Double(solutionRoute.count)
                        }
                        drawing.showsHead = !model.isShowingSolution
                        drawing.allMarkersFilled = model.isShowingSolution || model.isComplete

                        if !model.isShowingSolution && !model.isComplete {
                            drawing.nextCheckpoint = model.game.nextCheckpoint
                        }

                        if let hint = model.hint {
                            drawing.hintCells = hint.cells
                            drawing.hintTarget = hint.target
                            drawing.hintTargetIsWarning = hint.kind == .rewind
                        }

                        drawing.time = timeline.date.timeIntervalSinceReferenceDate
                        drawing.draw(&context, canvasSize: canvasSize)
                    }
                }
                .blur(radius: model.isPaused ? 14 : 0)

                ZipBoardTouchSurface(
                    shouldBegin: { canGrab(at: $0, side: side) },
                    onBegan: { handleBegan(at: $0, side: side) },
                    onMoved: { handleMoved(to: $0, side: side) },
                    onEnded: {
                        lastLocation = nil
                        lastCell = nil
                    }
                )

                if model.isPaused {
                    pauseOverlay
                }
            }
            .frame(width: side, height: side)
            .animation(.easeInOut(duration: 0.2), value: model.isPaused)
        }
        .accessibilityElement()
        .accessibilityLabel("Puzzle board, \(model.puzzle.size) by \(model.puzzle.size)")
        .accessibilityValue("\(model.game.path.count) of \(model.puzzle.cellCount) cells filled")
    }

    private var pauseOverlay: some View {
        Button {
            model.togglePause()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 54))
                    .symbolRenderingMode(.hierarchical)

                Text("Paused")
                    .font(.headline)

                Text("Tap to resume")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(settings.accent.color)
    }

    // MARK: - Touch handling

    private func canGrab(at location: CGPoint, side: CGFloat) -> Bool {
        guard model.canPlay,
              let cell = coreCell(
                at: location,
                cellSize: side / CGFloat(model.puzzle.size),
                requireCore: false
              ) else {
            return false
        }

        let path = model.game.path

        guard let head = path.last else {
            return model.puzzle.number(at: cell) == 1
        }

        return model.game.isVisited(cell) || head.isAdjacent(to: cell)
    }

    private func handleBegan(at location: CGPoint, side: CGFloat) {
        lastLocation = location
        lastCell = nil

        guard model.canPlay,
              let point = coreCell(
                at: location,
                cellSize: side / CGFloat(model.puzzle.size),
                requireCore: false
              ) else {
            return
        }

        model.touchBegan(at: point)
        lastCell = model.game.path.last ?? point
    }

    private func handleMoved(to location: CGPoint, side: CGFloat) {
        guard model.canPlay, let previous = lastLocation else { return }

        let cellSize = side / CGFloat(model.puzzle.size)
        let distance = hypot(location.x - previous.x, location.y - previous.y)
        let steps = max(1, Int((distance / (cellSize / 4)).rounded(.up)))

        for step in 1...steps {
            let fraction = CGFloat(step) / CGFloat(steps)

            let sample = CGPoint(
                x: previous.x + (location.x - previous.x) * fraction,
                y: previous.y + (location.y - previous.y) * fraction
            )

            guard let point = coreCell(
                at: sample,
                cellSize: cellSize,
                requireCore: true
            ), point != lastCell else {
                continue
            }

            let result = model.move(to: point)
            if result != .rejected {
                lastCell = model.game.path.last ?? point
            }
        }

        lastLocation = location
    }

    private func coreCell(
        at location: CGPoint,
        cellSize: CGFloat,
        requireCore: Bool
    ) -> GridPoint? {

        let count = model.puzzle.size

        guard location.x >= 0, location.y >= 0 else { return nil }

        let column = Int(location.x / cellSize)
        let row = Int(location.y / cellSize)

        guard row < count, column < count else { return nil }

        if requireCore {
            let offsetX = abs(location.x - (CGFloat(column) + 0.5) * cellSize)
            let offsetY = abs(location.y - (CGFloat(row) + 0.5) * cellSize)

            guard offsetX <= cellSize * 0.4,
                  offsetY <= cellSize * 0.4 else {
                return nil
            }
        }

        return GridPoint(row: row, column: column)
    }
}

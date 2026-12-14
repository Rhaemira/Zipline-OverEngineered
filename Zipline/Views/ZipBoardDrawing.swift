//
//  ZipBoardDrawing.swift
//  Zipline
//
//  Draws a board into a SwiftUI `Canvas`. Shared by the game board and the
//  board editor so both look identical.
//

import Foundation
import SwiftUI

struct ZipBoardDrawing {

    var size: Int
    var walls: Set<ZipWall>
    var checkpoints: [Int: GridPoint]
    var palette: ZipPalette

    var route: [GridPoint] = []
    var nextCheckpoint: Int?
    var rainbow = false
    var showsHead = false
    var allMarkersFilled = false
    var showsEdgeHandles = false
    var workerTraces: [ZipWorkerTrace] = []
    var workerTraceStart: Double?

    var hintCells: [GridPoint] = []
    var hintTarget: GridPoint?
    var hintTargetIsWarning = false

    /// Seconds, used to animate pulses.
    var time: Double = 0

    func draw(_ context: inout GraphicsContext, canvasSize: CGSize) {
        let cell = canvasSize.width / CGFloat(size)
        let visited = Set(route)

        // Board
        context.fill(
            Path(
                roundedRect: CGRect(origin: .zero, size: canvasSize),
                cornerRadius: min(26, cell * 0.34)
            ),
            with: .color(palette.boardBackground)
        )

        // Cells
        for row in 0..<size {
            for column in 0..<size {
                let point = GridPoint(row: row, column: column)

                let rect = CGRect(
                    x: CGFloat(column) * cell,
                    y: CGFloat(row) * cell,
                    width: cell,
                    height: cell
                ).insetBy(dx: cell * 0.045, dy: cell * 0.045)

                context.fill(
                    Path(roundedRect: rect, cornerRadius: max(4, cell * 0.2)),
                    with: .color(
                        visited.contains(point)
                            ? palette.cellVisited
                            : palette.cell
                    )
                )
            }
        }

        // Edge handles (editor, wall mode)
        if showsEdgeHandles {
            for row in 0..<size {
                for column in 0..<size {
                    let point = GridPoint(row: row, column: column)

                    if column + 1 < size {
                        let wall = ZipWall(
                            point,
                            GridPoint(row: row, column: column + 1)
                        )

                        if !walls.contains(wall) {
                            drawHandle(
                                &context,
                                at: CGPoint(
                                    x: CGFloat(column + 1) * cell,
                                    y: (CGFloat(row) + 0.5) * cell
                                ),
                                cell: cell
                            )
                        }
                    }

                    if row + 1 < size {
                        let wall = ZipWall(
                            point,
                            GridPoint(row: row + 1, column: column)
                        )

                        if !walls.contains(wall) {
                            drawHandle(
                                &context,
                                at: CGPoint(
                                    x: (CGFloat(column) + 0.5) * cell,
                                    y: CGFloat(row + 1) * cell
                                ),
                                cell: cell
                            )
                        }
                    }
                }
            }
        }

        // Walls
        for wall in walls {
            let a = wall.first
            let b = wall.second
            var path = Path()

            if a.row == b.row {
                let x = CGFloat(max(a.column, b.column)) * cell
                let y = (CGFloat(a.row) + 0.5) * cell

                path.move(to: CGPoint(x: x, y: y - cell * 0.40))
                path.addLine(to: CGPoint(x: x, y: y + cell * 0.40))
            } else {
                let x = (CGFloat(a.column) + 0.5) * cell
                let y = CGFloat(max(a.row, b.row)) * cell

                path.move(to: CGPoint(x: x - cell * 0.40, y: y))
                path.addLine(to: CGPoint(x: x + cell * 0.40, y: y))
            }

            context.stroke(
                path,
                with: .color(palette.wall),
                style: StrokeStyle(
                    lineWidth: max(4, cell * 0.11),
                    lineCap: .round
                )
            )
        }

        // Parallel worker exploration, drawn underneath the final route.
        // Each worker replays its recorded search frames once, then holds its final path.
        for trace in workerTraces {
            guard !trace.frames.isEmpty else { continue }

            let frame: [GridPoint]
            if let workerTraceStart {
                let elapsed = max(0, time - workerTraceStart)
                let frameIndex = min(
                    trace.frames.count - 1,
                    Int(elapsed * 12)
                )
                frame = trace.frames[frameIndex]
            } else {
                frame = trace.frames[trace.frames.count - 1]
            }

            guard frame.count > 1 else { continue }
            var tracePath = Path()
            tracePath.move(to: center(of: frame[0], cell: cell))
            for point in frame.dropFirst() {
                tracePath.addLine(to: center(of: point, cell: cell))
            }

            let hue = Double(trace.workerIndex % 8) / 8.0
            let color = Color(hue: hue, saturation: 0.72, brightness: 0.96)
            context.stroke(
                tracePath,
                with: .color(color.opacity(trace.isWinner ? 0.30 : 0.43)),
                style: StrokeStyle(
                    lineWidth: max(2, cell * 0.085),
                    lineCap: .round,
                    lineJoin: .round,
                    dash: [cell * 0.16, cell * 0.12]
                )
            )
        }

        // Route
        if route.count > 1 {
            if rainbow {
                for index in 0..<(route.count - 1) {
                    var segment = Path()
                    segment.move(to: center(of: route[index], cell: cell))
                    segment.addLine(to: center(of: route[index + 1], cell: cell))

                    let hue = Double(index) / Double(route.count) * 0.86

                    context.stroke(
                        segment,
                        with: .color(
                            Color(hue: hue, saturation: 0.72, brightness: 1.0)
                        ),
                        style: StrokeStyle(
                            lineWidth: max(5, cell * 0.2),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }
            } else {
                var path = Path()
                path.move(to: center(of: route[0], cell: cell))

                for point in route.dropFirst() {
                    path.addLine(to: center(of: point, cell: cell))
                }

                context.stroke(
                    path,
                    with: .color(palette.accent.opacity(0.28)),
                    style: StrokeStyle(
                        lineWidth: cell * 0.38,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                context.stroke(
                    path,
                    with: .color(palette.accent),
                    style: StrokeStyle(
                        lineWidth: cell * 0.19,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                context.stroke(
                    path,
                    with: .color(Color.white.opacity(0.35)),
                    style: StrokeStyle(
                        lineWidth: cell * 0.05,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }

        let pulse = (sin(time * 3.2) + 1) / 2

        // Hint ghost route
        if hintCells.count > 1 {
            var path = Path()
            path.move(to: center(of: hintCells[0], cell: cell))

            for point in hintCells.dropFirst() {
                path.addLine(to: center(of: point, cell: cell))
            }

            context.stroke(
                path,
                with: .color(palette.hint.opacity(0.9)),
                style: StrokeStyle(
                    lineWidth: cell * 0.14,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: [0.1, cell * 0.3],
                    dashPhase: -CGFloat(time) * cell * 0.5
                )
            )

            for point in hintCells.dropFirst() {
                let position = center(of: point, cell: cell)
                let radius = cell * (0.11 + 0.04 * pulse)

                context.fill(
                    Path(ellipseIn: CGRect(
                        x: position.x - radius,
                        y: position.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )),
                    with: .color(palette.hint)
                )
            }
        }

        // Checkpoint markers
        for (number, point) in checkpoints {
            let position = center(of: point, cell: cell)
            let tile = cell * 0.58

            let rect = CGRect(
                x: position.x - tile / 2,
                y: position.y - tile / 2,
                width: tile,
                height: tile
            )

            let shape = Path(roundedRect: rect, cornerRadius: tile * 0.32)

            let isDone = allMarkersFilled || visited.contains(point)
            let isNext = !allMarkersFilled && nextCheckpoint == number

            if isNext {
                let grow = tile * (0.10 + 0.10 * pulse)

                context.stroke(
                    Path(
                        roundedRect: rect.insetBy(dx: -grow, dy: -grow),
                        cornerRadius: tile * 0.32 + grow
                    ),
                    with: .color(palette.accent.opacity(0.75 - 0.4 * pulse)),
                    lineWidth: max(2, cell * 0.045)
                )
            }

            if isDone {
                context.fill(shape, with: .color(palette.accent))
                context.stroke(
                    shape,
                    with: .color(Color.white.opacity(0.4)),
                    lineWidth: max(1, cell * 0.02)
                )
            } else if isNext {
                context.fill(shape, with: .color(palette.markerNext))
                context.stroke(
                    shape,
                    with: .color(palette.accent),
                    lineWidth: max(2, cell * 0.04)
                )
            } else {
                context.fill(shape, with: .color(palette.markerIdle))
            }

            let textColor: Color = isDone
                ? .white
                : (isNext ? palette.accent : palette.markerIdleText)

            context.draw(
                Text("\(number)")
                    .font(.system(
                        size: cell * (number > 9 ? 0.25 : 0.3),
                        weight: .bold,
                        design: .rounded
                    ))
                    .foregroundColor(textColor),
                at: position
            )
        }

        // Hint target ring
        if let target = hintTarget {
            let position = center(of: target, cell: cell)
            let side = cell * (0.82 + 0.06 * pulse)

            context.stroke(
                Path(
                    roundedRect: CGRect(
                        x: position.x - side / 2,
                        y: position.y - side / 2,
                        width: side,
                        height: side
                    ),
                    cornerRadius: side * 0.28
                ),
                with: .color(
                    hintTargetIsWarning ? palette.danger : palette.hint
                ),
                lineWidth: max(3, cell * 0.06)
            )
        }

        // The little character at the end of the route.
        if showsHead,
           !rainbow,
           let head = route.last,
           !checkpoints.values.contains(head) {
            drawHead(&context, head: head, cell: cell)
        }
    }

    // MARK: - Pieces

    private func drawHandle(
        _ context: inout GraphicsContext,
        at position: CGPoint,
        cell: CGFloat
    ) {
        let radius = max(2.5, cell * 0.06)

        context.fill(
            Path(ellipseIn: CGRect(
                x: position.x - radius,
                y: position.y - radius,
                width: radius * 2,
                height: radius * 2
            )),
            with: .color(palette.wall.opacity(0.35))
        )
    }

    private func drawHead(
        _ context: inout GraphicsContext,
        head: GridPoint,
        cell: CGFloat
    ) {
        let position = center(of: head, cell: cell)
        let radius = cell * 0.22

        let body = Path(ellipseIn: CGRect(
            x: position.x - radius,
            y: position.y - radius,
            width: radius * 2,
            height: radius * 2
        ))

        context.fill(body, with: .color(.white))
        context.stroke(
            body,
            with: .color(palette.accent),
            lineWidth: max(2, cell * 0.04)
        )

        var forward = CGPoint(x: 0, y: 0.4)

        if route.count > 1 {
            let previous = route[route.count - 2]

            forward = CGPoint(
                x: CGFloat(head.column - previous.column),
                y: CGFloat(head.row - previous.row)
            )
        }

        let sideways = CGPoint(x: -forward.y, y: forward.x)

        for sign: CGFloat in [-1, 1] {
            let eye = CGPoint(
                x: position.x + forward.x * radius * 0.30 + sideways.x * radius * 0.40 * sign,
                y: position.y + forward.y * radius * 0.30 + sideways.y * radius * 0.40 * sign
            )

            let eyeRadius = radius * 0.17

            context.fill(
                Path(ellipseIn: CGRect(
                    x: eye.x - eyeRadius,
                    y: eye.y - eyeRadius,
                    width: eyeRadius * 2,
                    height: eyeRadius * 2.4
                )),
                with: .color(palette.eye)
            )
        }
    }

    private func center(of point: GridPoint, cell: CGFloat) -> CGPoint {
        CGPoint(
            x: (CGFloat(point.column) + 0.5) * cell,
            y: (CGFloat(point.row) + 0.5) * cell
        )
    }
}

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
    var workerRaceProgress: Double = 1
    var workerRevealBlend: Double = 1
    var routeProgress: Double?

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

        // Independent, color-coded maze explorers. Their heads interpolate
        // between recorded search frames so they visibly walk rather than jump.
        if workerRevealBlend < 0.99 {
            for trace in workerTraces {
                let frames = trace.frames
                guard let firstFrame = frames.first,
                      let firstPoint = firstFrame.first else { continue }

                let cursor = min(
                    Double(max(0, frames.count - 1)),
                    max(0, workerRaceProgress) * Double(max(0, frames.count - 1))
                )
                let frameIndex = min(frames.count - 1, Int(cursor))
                let nextIndex = min(frameIndex + 1, frames.count - 1)
                let frameFraction = CGFloat(cursor - Double(frameIndex))
                let frame = frames[frameIndex]
                let nextFrame = frames[nextIndex]
                guard let head = frame.last else { continue }

                let workerColor = Self.workerColors[
                    trace.workerIndex % Self.workerColors.count
                ]
                let workerAlpha = trace.isWinner ? 1.0 : (1.0 - workerRevealBlend)
                guard workerAlpha > 0.02 else { continue }

                let laneShift = (
                    CGFloat(trace.workerIndex) -
                    (CGFloat(workerTraces.count - 1) * 0.5)
                ) * cell * 0.07

                func shiftedCenter(_ point: GridPoint) -> CGPoint {
                    let pointCenter = center(of: point, cell: cell)
                    return CGPoint(
                        x: pointCenter.x + laneShift,
                        y: pointCenter.y + laneShift * 0.6
                    )
                }

                let headA = shiftedCenter(head)
                let nextPoint = nextFrame.last ?? head
                let headB = shiftedCenter(nextPoint)
                let adjacentMove = head == nextPoint || head.isAdjacent(to: nextPoint)
                let animatedHead: CGPoint
                if adjacentMove {
                    animatedHead = CGPoint(
                        x: headA.x + (headB.x - headA.x) * frameFraction,
                        y: headA.y + (headB.y - headA.y) * frameFraction
                    )
                } else {
                    animatedHead = frameFraction < 0.5 ? headA : headB
                }

                var tracePath = Path()
                tracePath.move(to: shiftedCenter(firstPoint))
                for point in frame.dropFirst() {
                    tracePath.addLine(to: shiftedCenter(point))
                }
                if adjacentMove,
                   nextFrame.count > frame.count,
                   frameFraction > 0.01 {
                    tracePath.addLine(to: animatedHead)
                }

                context.stroke(
                    tracePath,
                    with: .color(workerColor.opacity(0.22 * workerAlpha)),
                    style: StrokeStyle(
                        lineWidth: cell * 0.24,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                context.stroke(
                    tracePath,
                    with: .color(workerColor.opacity(0.92 * workerAlpha)),
                    style: StrokeStyle(
                        lineWidth: max(2, cell * 0.11),
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                var direction = CGPoint(x: headB.x - headA.x, y: headB.y - headA.y)
                if hypot(direction.x, direction.y) < 0.001, frame.count > 1 {
                    let previous = shiftedCenter(frame[frame.count - 2])
                    direction = CGPoint(x: headA.x - previous.x, y: headA.y - previous.y)
                }

                drawWorker(
                    &context,
                    at: animatedHead,
                    direction: direction,
                    color: workerColor,
                    workerNumber: trace.workerIndex + 1,
                    cell: cell,
                    alpha: workerAlpha
                )
            }
        }

        // Winning route: the parallel explorer trails fade out first, then
        // the winning route is revealed. Without worker traces, reveal one
        // cell at a time like Android's single-route playback.
        let routeAlpha = workerTraces.isEmpty ? 1.0 : workerRevealBlend
        let requestedProgress = routeProgress ?? Double(route.count)
        let clampedProgress = min(Double(route.count), max(0, requestedProgress))
        let wholeCount = min(route.count, Int(clampedProgress))
        let fraction = CGFloat(clampedProgress - Double(wholeCount))

        if route.count > 1, wholeCount >= 1, routeAlpha > 0.01 {
            let hasPartialSegment = wholeCount < route.count && fraction > 0.001

            if rainbow {
                let segmentCount = max(0, wholeCount - 1) + (hasPartialSegment ? 1 : 0)
                for index in 0..<segmentCount {
                    let start = center(of: route[index], cell: cell)
                    let end: CGPoint
                    if index + 1 < wholeCount {
                        end = center(of: route[index + 1], cell: cell)
                    } else {
                        let next = center(of: route[wholeCount], cell: cell)
                        end = CGPoint(
                            x: start.x + (next.x - start.x) * fraction,
                            y: start.y + (next.y - start.y) * fraction
                        )
                    }

                    var segment = Path()
                    segment.move(to: start)
                    segment.addLine(to: end)
                    let hue = Double(index) / Double(max(1, route.count)) * 0.86
                    context.stroke(
                        segment,
                        with: .color(
                            Color(hue: hue, saturation: 0.72, brightness: 1.0)
                                .opacity(routeAlpha)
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

                if wholeCount > 1 {
                    for point in route[1..<wholeCount] {
                        path.addLine(to: center(of: point, cell: cell))
                    }
                }

                if hasPartialSegment {
                    let start = center(of: route[wholeCount - 1], cell: cell)
                    let next = center(of: route[wholeCount], cell: cell)
                    path.addLine(to: CGPoint(
                        x: start.x + (next.x - start.x) * fraction,
                        y: start.y + (next.y - start.y) * fraction
                    ))
                }

                context.stroke(
                    path,
                    with: .color(palette.accent.opacity(0.28 * routeAlpha)),
                    style: StrokeStyle(
                        lineWidth: cell * 0.38,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                context.stroke(
                    path,
                    with: .color(palette.accent.opacity(routeAlpha)),
                    style: StrokeStyle(
                        lineWidth: cell * 0.19,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                context.stroke(
                    path,
                    with: .color(Color.white.opacity(0.35 * routeAlpha)),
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

    private static let workerColors: [Color] = [
        Color(red: 6.0 / 255, green: 182.0 / 255, blue: 212.0 / 255),  // cyan
        Color(red: 245.0 / 255, green: 158.0 / 255, blue: 11.0 / 255), // amber
        Color(red: 236.0 / 255, green: 72.0 / 255, blue: 153.0 / 255), // rose
        Color(red: 16.0 / 255, green: 185.0 / 255, blue: 129.0 / 255)  // emerald
    ]

    private func drawWorker(
        _ context: inout GraphicsContext,
        at position: CGPoint,
        direction: CGPoint,
        color: Color,
        workerNumber: Int,
        cell: CGFloat,
        alpha: Double
    ) {
        let radius = cell * 0.19
        let halo = Path(ellipseIn: CGRect(
            x: position.x - radius * 1.45,
            y: position.y - radius * 1.45,
            width: radius * 2.9,
            height: radius * 2.9
        ))
        context.fill(halo, with: .color(color.opacity(0.28 * alpha)))

        let face = Path(ellipseIn: CGRect(
            x: position.x - radius,
            y: position.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
        context.fill(face, with: .color(Color.white.opacity(alpha)))
        context.stroke(
            face,
            with: .color(color.opacity(alpha)),
            lineWidth: max(2, cell * 0.045)
        )

        let length = hypot(direction.x, direction.y)
        let forward = length > 0.001
            ? CGPoint(x: direction.x / length, y: direction.y / length)
            : CGPoint(x: 0, y: 1)
        let sideways = CGPoint(x: -forward.y, y: forward.x)
        let eyeRadius = radius * 0.16

        for sign: CGFloat in [-1, 1] {
            let eye = CGPoint(
                x: position.x + forward.x * radius * 0.28 + sideways.x * radius * 0.36 * sign,
                y: position.y + forward.y * radius * 0.28 + sideways.y * radius * 0.36 * sign
            )
            context.fill(
                Path(ellipseIn: CGRect(
                    x: eye.x - eyeRadius,
                    y: eye.y - eyeRadius,
                    width: eyeRadius * 2,
                    height: eyeRadius * 2
                )),
                with: .color(color.opacity(alpha))
            )
        }

        let badgeRadius = radius * 0.56
        let badgeCenter = CGPoint(
            x: position.x + radius * 0.72,
            y: position.y - radius * 0.72
        )
        let badge = Path(ellipseIn: CGRect(
            x: badgeCenter.x - badgeRadius,
            y: badgeCenter.y - badgeRadius,
            width: badgeRadius * 2,
            height: badgeRadius * 2
        ))
        context.fill(badge, with: .color(color.opacity(alpha)))
        context.draw(
            Text("\(workerNumber)")
                .font(.system(size: max(6, badgeRadius * 1.25), weight: .bold, design: .rounded))
                .foregroundColor(.white),
            at: badgeCenter
        )
    }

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

//
//  ZiplineLiveActivity.swift
//  ZiplineWidgets
//

import ActivityKit
import SwiftUI
import WidgetKit

private typealias ZipState = ZiplineActivityAttributes.ContentState

private func zipAccentColor(for state: ZipState) -> Color {
    (ZipAccent(rawValue: state.accent) ?? .violet).color
}

// MARK: - Widget

struct ZiplineLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ZiplineActivityAttributes.self) { context in
            ZiplineLockScreenView(
                attributes: context.attributes,
                state: context.state
            )
            .activityBackgroundTint(Color.black.opacity(0.80))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in
            let accent = zipAccentColor(for: context.state)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ZiplineBadge(accent: accent, size: 34)
                        .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ZiplineTimerText(state: context.state)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .frame(width: 96, alignment: .trailing)
                        .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(title(for: context.attributes))
                        .font(.headline)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    ZiplineProgressRow(state: context.state, accent: accent)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: symbol(for: context.state))
                    .foregroundStyle(accent)
            } compactTrailing: {
                ZiplineTimerText(state: context.state)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .frame(width: 48, alignment: .trailing)
            } minimal: {
                ZiplineProgressRing(state: context.state, accent: accent)
            }
            .keylineTint(accent)
        }
    }

    private func title(for attributes: ZiplineActivityAttributes) -> String {
        "Zipline · \(attributes.boardSize)×\(attributes.boardSize) · \(attributes.difficulty)"
    }

    private func symbol(for state: ZipState) -> String {
        switch state.status {
        case .running: "point.topleft.down.curvedto.point.bottomright.up"
        case .paused: "pause.fill"
        case .solved: "checkmark.circle.fill"
        }
    }
}

// MARK: - Lock Screen

private struct ZiplineLockScreenView: View {

    let attributes: ZiplineActivityAttributes
    let state: ZipState

    var body: some View {
        let accent = zipAccentColor(for: state)

        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ZiplineBadge(accent: accent, size: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Zipline")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text("\(attributes.boardSize)×\(attributes.boardSize) · \(attributes.difficulty)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer(minLength: 8)

                ZiplineTimerText(state: state)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 112, alignment: .trailing)
                    .minimumScaleFactor(0.7)
            }

            ZiplineProgressRow(state: state, accent: accent)
        }
        .padding(16)
    }
}

// MARK: - Pieces

private struct ZiplineTimerText: View {

    let state: ZipState

    private var showsHours: Bool {
        let reference = state.frozenAt ?? .now
        return reference.timeIntervalSince(state.timerStart) >= 3600
    }

    var body: some View {
        Text(
            timerInterval: state.timerStart...Date.distantFuture,
            pauseTime: state.frozenAt,
            countsDown: false,
            showsHours: showsHours
        )
        .monospacedDigit()
        .lineLimit(1)
        .multilineTextAlignment(.trailing)
    }
}

private struct ZiplineProgressRow: View {

    let state: ZipState
    let accent: Color

    private var label: String {
        switch state.status {
        case .running: "\(state.filledCells) of \(state.totalCells) cells"
        case .paused: "Paused · \(state.filledCells) of \(state.totalCells) cells"
        case .solved: "Solved!"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(
                value: Double(state.filledCells),
                total: Double(max(state.totalCells, 1))
            )
            .tint(accent)

            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}

private struct ZiplineProgressRing: View {

    let state: ZipState
    let accent: Color

    private var fraction: Double {
        Double(state.filledCells) / Double(max(state.totalCells, 1))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(accent.opacity(0.28), lineWidth: 3)

            Circle()
                .trim(from: 0, to: fraction)
                .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))

            Image(systemName: state.status == .solved ? "checkmark" : "timer")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(accent)
        }
        .padding(2)
    }
}

private struct ZiplineBadge: View {

    let accent: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [accent.opacity(0.95), accent.opacity(0.6)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            )
    }
}

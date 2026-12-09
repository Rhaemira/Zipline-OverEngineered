//
//  ZipCompletionView.swift
//  Zipline
//

import Foundation
import SwiftUI
import UIKit

struct ZipCompletionView: View {

    @EnvironmentObject private var settings: ZipSettings

    let result: ZipResult
    let dailyStreak: Int
    let dailyBestStreak: Int
    let onNewPuzzle: () -> Void
    let onClose: () -> Void

    @State private var celebrate = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: result.isNewBest ? "trophy.fill" : "checkmark.seal.fill")
                .font(.system(size: 48))
                .foregroundStyle(
                    LinearGradient(
                        colors: [settings.accent.lightColor, settings.accent.color],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .symbolEffect(.bounce, value: celebrate)
                .padding(.top, 4)

            VStack(spacing: 4) {
                Text(result.isDaily ? "Daily challenge complete" : (result.isNewBest ? "New best time!" : "Puzzle solved"))
                    .font(.system(.title2, design: .rounded, weight: .bold))

                Text(ZipGameModel.format(result.time))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(settings.accent.color)
            }

            VStack(spacing: 8) {
                if result.isDaily {
                    Label("Daily challenge", systemImage: "calendar")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(settings.accent.color)
                    row("Current streak", "\(dailyStreak) days")
                    row("Best streak", "\(dailyBestStreak) days")
                }

                if let best = result.bestTime, !result.isNewBest {
                    row("Best time", ZipGameModel.format(best))
                }

                row("Hints used", "\(result.hintsUsed)")

                if result.usedSolution {
                    Text("Solution was revealed, so this solve doesn't count toward best times.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if result.hintsUsed > 0 {
                    Text("Solve without hints to set a best time.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if result.isCustom {
                    Text("Custom boards don't record best times.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            VStack(spacing: 8) {
                Button {
                    onNewPuzzle()
                } label: {
                    Label("New Puzzle", systemImage: "sparkles")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if result.isDaily {
                    ShareLink(item: shareSummary) {
                        Label("Share result", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.vertical, 4)
                }

                Button("Close", action: onClose)
                    .font(.subheadline.weight(.medium))
                    .padding(.vertical, 2)
            }
        }
        .padding(20)
        .onAppear { celebrate = true }
    }

    private var shareSummary: String {
        let date = result.dailyDateKey ?? "Today's challenge"
        let status = result.hintsUsed == 0 && !result.usedSolution ? "Clean solve" : "Assisted solve"
        return "Zipline Daily · \(date)\nSolved in \(ZipGameModel.format(result.time)) · \(status)\nStreak: \(dailyStreak) days (best: \(dailyBestStreak))\nCan you beat my time?"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}

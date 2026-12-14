//
//  ZipSettingsView.swift
//  Zipline
//

import Foundation
import SwiftUI
import UIKit

struct ZipSettingsView: View {

    @EnvironmentObject private var settings: ZipSettings
    @Environment(\.dismiss) private var dismiss

    let stats: ZipStatsStore

    @State private var confirmReset = false
    @State private var showReminderPermissionAlert = false

    private struct BestRecord: Identifiable {
        let id: String
        let boardLabel: String
        let modeLabel: String
        let time: TimeInterval
    }

    private var formattedRecords: [BestRecord] {
        stats.bestTimes.keys.sorted().compactMap { key in
            guard let time = stats.bestTimes[key] else { return nil }
            let parts = key.split(separator: "|").map(String.init)
            if parts.count == 3 {
                return BestRecord(
                    id: key,
                    boardLabel: "\(parts[0]) · \(parts[1])",
                    modeLabel: parts[2] == "walls" ? "Walls" : "Open",
                    time: time
                )
            }
            return BestRecord(
                id: key,
                boardLabel: key.replacingOccurrences(of: "|", with: " · "),
                modeLabel: "",
                time: time
            )
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $settings.appearance) {
                        ForEach(ZipAppearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(ZipAccent.allCases) { option in
                                swatch(option)
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                    }
                }

                Section("Feedback") {
                    Toggle("Haptics", isOn: $settings.hapticsEnabled)
                }

                Section("Live Puzzle Activity") {
                    Toggle("Live Puzzle Activity", isOn: $settings.liveActivityEnabled)
                    Text("Show your running timer and filled-cell progress in the Dynamic Island and on the Lock Screen while you play.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Toggle("Daily reminder", isOn: $settings.dailyReminderEnabled)
                        .onChange(of: settings.dailyReminderEnabled) { _, enabled in
                            Task {
                                let success = await ZipReminderScheduler.shared.configure(
                                    enabled: enabled,
                                    at: settings.dailyReminderTime
                                )
                                if !success && enabled {
                                    settings.dailyReminderEnabled = false
                                    showReminderPermissionAlert = true
                                }
                            }
                        }

                    if settings.dailyReminderEnabled {
                        DatePicker(
                            "Remind me at",
                            selection: $settings.dailyReminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: settings.dailyReminderTime) { _, newTime in
                            guard settings.dailyReminderEnabled else { return }
                            Task {
                                let success = await ZipReminderScheduler.shared.configure(
                                    enabled: true,
                                    at: newTime
                                )
                                if !success {
                                    settings.dailyReminderEnabled = false
                                    showReminderPermissionAlert = true
                                }
                            }
                        }
                    }

                    Text("Reminders use your device's local time. The daily puzzle itself resets at midnight Pacific.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Daily rhythm")
                }

                Section("Home Screen & Lock Screen") {
                    Label("Daily Zip", systemImage: "rectangle.inset.filled")
                        .font(.subheadline.weight(.medium))
                    Text("See today's puzzle number, board size, difficulty, and streak. The large widget includes streak momentum; circular, rectangular, and inline Lock Screen variants are also available.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Label("Quick Play", systemImage: "play.rectangle")
                        .font(.subheadline.weight(.medium))
                    Text("Automatically opens the Daily Challenge until today's route is complete, then switches to Quick Play.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Label("Stats Arena", systemImage: "chart.bar.xaxis")
                        .font(.subheadline.weight(.medium))
                    Text("Shows your current streak, total puzzles solved, and best time, with shortcuts to the daily puzzle and a new game.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Text("Add a widget by touching and holding your Home or Lock Screen, choosing Edit, then Add Widgets.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Statistics") {
                    LabeledContent("Puzzles solved", value: "\(stats.solvedCount)")

                    if formattedRecords.isEmpty {
                        Text("Solve a puzzle without hints to set a best time.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(formattedRecords) { record in
                            HStack(spacing: 8) {
                                Text(record.boardLabel)

                                if !record.modeLabel.isEmpty {
                                    Text(record.modeLabel)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            Color.secondary.opacity(0.14),
                                            in: Capsule()
                                        )
                                }

                                Spacer()

                                Text(ZipGameModel.format(record.time))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }

                    Button("Reset statistics", role: .destructive) {
                        confirmReset = true
                    }
                    .disabled(stats.solvedCount == 0 && stats.bestTimes.isEmpty)
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert("Notifications are unavailable", isPresented: $showReminderPermissionAlert) {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("Allow notifications for Zipline in iOS Settings to schedule your daily reminder.")
            }
            .confirmationDialog(
                "Reset all statistics?",
                isPresented: $confirmReset,
                titleVisibility: .visible
            ) {
                Button("Reset", role: .destructive) { stats.reset() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func swatch(_ option: ZipAccent) -> some View {
        let isSelected = settings.accent == option

        return Button {
            settings.accent = option
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [option.lightColor, option.color],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
                .overlay(
                    Circle()
                        .strokeBorder(option.color.opacity(isSelected ? 0.9 : 0), lineWidth: 2)
                        .frame(width: 44, height: 44)
                )
                .frame(width: 44, height: 44)

                Text(option.title)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

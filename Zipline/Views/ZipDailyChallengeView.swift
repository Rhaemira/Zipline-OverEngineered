//
//  ZipDailyChallengeView.swift
//  Zipline
//

import SwiftUI
import UIKit

struct ZipDailyChallengeView: View {
    @Bindable var model: ZipGameModel
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: ZipSettings

    @State private var isLoadingArchive = false

    private var store: ZipDailyChallengeStore { model.dailyChallenges }
    private var achievementList: [ZipAchievement] {
        ZipAchievementCatalog.achievements(from: store)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    statsStrip
                    milestoneCard
                    achievements
                    archive
                    linkedinCard
                }
                .padding(16)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Daily Challenge")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task { await store.loadToday() }
        }
        .zipThemed(settings)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("ZIPLINE DAILY", systemImage: "sun.max.fill")
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(settings.accent.color)
                Spacer()
                if store.completedToday {
                    Label("Completed", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text("NEW EVERY DAY")
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }
            }

            if store.isLoading || store.today == nil {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing today's puzzle…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 130, alignment: .center)
            } else if let challenge = store.today {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Puzzle #\(challenge.number)")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Text(challenge.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(challenge.puzzle.size) × \(challenge.puzzle.size)  ·  \(challenge.puzzle.difficulty?.rawValue ?? "Daily")")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(settings.accent.color)
                    }
                    Spacer()
                    miniBoard(size: challenge.puzzle.size)
                        .frame(width: 92, height: 92)
                }

                Button {
                    model.loadDailyChallenge(challenge)
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: store.completedToday ? "arrow.counterclockwise" : "play.fill")
                        Text(store.completedToday ? "Play today's puzzle again" : "Play today's challenge")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(
                        LinearGradient(
                            colors: [settings.accent.lightColor, settings.accent.color],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }

            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let reset = ZipDailyCalendar.nextMidnight(after: timeline.date)
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text("NEXT PUZZLE IN \(countdownString(reset.timeIntervalSince(timeline.date)))")
                        .monospacedDigit()
                }
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.regularMaterial)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(settings.accent.color.opacity(0.13))
                        .frame(width: 180, height: 180)
                        .blur(radius: 38)
                        .offset(x: 45, y: -75)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(settings.accent.color.opacity(0.20), lineWidth: 1)
        }
        .shadow(color: settings.accent.color.opacity(0.09), radius: 20, x: 0, y: 10)
    }

    private var statsStrip: some View {
        HStack(spacing: 0) {
            stat(value: "\(store.currentStreak)", label: "DAY STREAK", icon: "flame.fill", color: .orange)
            Divider().frame(height: 42)
            stat(value: "\(store.completionCount)", label: "COMPLETED", icon: "checkmark.circle.fill", color: .green)
            Divider().frame(height: 42)
            stat(value: "\(store.longestStreak)", label: "BEST STREAK", icon: "trophy.fill", color: .yellow)
        }
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.045), lineWidth: 1)
        }
        .animation(.snappy(duration: 0.28), value: store.currentStreak)
        .animation(.snappy(duration: 0.28), value: store.completionCount)
    }

    private var milestoneCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Streak milestone", systemImage: "medal.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let milestone = store.nextStreakMilestone {
                    Text("\(milestone) days")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(settings.accent.color)
                } else {
                    Text("Legendary")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                }
            }

            if let milestone = store.nextStreakMilestone {
                ProgressView(value: min(1, Double(store.currentStreak) / Double(milestone)))
                    .tint(settings.accent.color)
                Text("\(max(0, milestone - store.currentStreak)) more consecutive day\(milestone - store.currentStreak == 1 ? "" : "s") to reach your next milestone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("You've reached every current streak milestone. Keep the chain alive.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                Label("\(store.cleanCompletionCount) clean", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Label("\(store.assistedCompletionCount) assisted", systemImage: "lightbulb.fill")
                    .foregroundStyle(.secondary)
            }
            .font(.caption.weight(.medium))
        }
        .padding(15)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var achievements: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Achievements")
                    .font(.title3.weight(.bold))
                    .contentTransition(.numericText())
                Spacer()
                Text("\(achievementList.filter(\.isUnlocked).count) / \(achievementList.count) UNLOCKED")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(achievementList) { achievement in
                    achievementCard(achievement)
                }
            }
        }
    }

    private func achievementCard(_ achievement: ZipAchievement) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: achievement.isUnlocked ? achievement.symbol : "lock.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(achievement.isUnlocked ? settings.accent.color : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(
                        (achievement.isUnlocked ? settings.accent.color : Color.secondary).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                Spacer(minLength: 0)
                if achievement.isUnlocked {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .font(.caption)
                }
            }

            Text(achievement.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(achievement.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)

            ProgressView(value: achievement.fractionCompleted)
                .tint(achievement.isUnlocked ? .green : settings.accent.color)

            Text("\(min(achievement.progress, achievement.target)) / \(achievement.target)")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(achievement.isUnlocked ? settings.accent.color.opacity(0.24) : Color.primary.opacity(0.045), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(achievement.title). \(achievement.detail). \(achievement.isUnlocked ? "Unlocked" : "Progress \(achievement.progress) of \(achievement.target)")")
    }

    private func countdownString(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int(interval / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)H \(minutes)M" : "\(minutes)M"
    }

    private func stat(value: String, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 5) {
            Label(value, systemImage: icon)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(color)
                .labelStyle(.titleAndIcon)
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var archive: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Puzzle archive")
                    .font(.title3.weight(.bold))
                Spacer()
                Text("RECENT + COMPLETED")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 0) {
                ForEach(archiveDates, id: \.self) { date in
                    archiveRow(for: date)
                    Divider().padding(.leading, 54)
                }
            }
            .padding(.horizontal, 14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var archiveDates: [Date] {
        let calendar = ZipDailyChallengeStore.pacificCalendar
        let recent = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: .now))
        }
        let completed = store.records.compactMap {
            ZipDailyChallengeStore.date(from: $0.dateKey)
        }
        return Array(Set(recent + completed)).sorted(by: >)
    }

    private func archiveRow(for date: Date) -> some View {
        let key = ZipDailyChallengeStore.dateKey(for: date)
        let record = store.record(for: key)
        let isToday = key == store.currentDateKey
        return Button {
            guard !isToday else {
                if let today = store.today {
                    model.loadDailyChallenge(today)
                    dismiss()
                }
                return
            }
            isLoadingArchive = true
            Task {
                let challenge = await store.challenge(for: date)
                model.loadDailyChallenge(challenge)
                isLoadingArchive = false
                dismiss()
            }
        } label: {
            HStack(spacing: 12) {
                VStack(spacing: 1) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text(date.formatted(.dateTime.day()))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .frame(width: 38, height: 42)
                .background(settings.accent.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 3) {
                    Text(isToday ? "Today" : date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(record.map { ZipGameModel.format($0.elapsed) + ($0.isAssisted ? " · Assisted" : " · Clean solve") } ?? "Ready to play")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if record != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLoadingArchive)
    }

    private var linkedinCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Bring your LinkedIn puzzle", systemImage: "square.and.arrow.down")
                .font(.headline)
            Text("Import a screenshot of LinkedIn Daily Zip and keep it alongside your daily challenges.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Link(destination: URL(string: "https://www.linkedin.com/games/zip")!) {
                Label("Open LinkedIn Daily Zip", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func miniBoard(size: Int) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: size)
        return LazyVGrid(columns: columns, spacing: 3) {
            ForEach(0..<(size * size), id: \.self) { index in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(settings.accent.color.opacity((index % 3 == 0) ? 0.75 : 0.16))
            }
        }
        .padding(8)
        .background(settings.accent.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }
}

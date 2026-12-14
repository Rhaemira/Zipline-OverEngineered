//
//  ZiplineStatsArenaWidget.swift
//  Daily streak and lifetime statistics, matching Android's Stats Arena widget.
//

import SwiftUI
import WidgetKit

private nonisolated struct ZipStatsArenaEntry: TimelineEntry {
    let date: Date
    let daily: ZipWidgetSnapshot?
    let stats: ZipWidgetStatsSnapshot?
    let accent: String
}

private nonisolated struct ZipStatsArenaProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZipStatsArenaEntry {
        ZipStatsArenaEntry(date: .now, daily: nil, stats: nil, accent: "violet")
    }

    func getSnapshot(in context: Context, completion: @escaping (ZipStatsArenaEntry) -> Void) {
        completion(ZipStatsArenaEntry(date: .now, daily: loadDaily(), stats: loadStats(), accent: loadAccent()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZipStatsArenaEntry>) -> Void) {
        let now = Date.now
        let entry = ZipStatsArenaEntry(date: now, daily: loadDaily(), stats: loadStats(), accent: loadAccent())
        completion(Timeline(entries: [entry], policy: .after(ZipDailyCalendar.nextMidnight(after: now))))
    }

    private func loadDaily() -> ZipWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier),
              let data = defaults.data(forKey: ZipWidgetSnapshot.storageKey) else { return nil }
        return try? JSONDecoder().decode(ZipWidgetSnapshot.self, from: data)
    }

    private func loadStats() -> ZipWidgetStatsSnapshot? {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier),
              let data = defaults.data(forKey: ZipWidgetStatsSnapshot.storageKey) else { return nil }
        return try? JSONDecoder().decode(ZipWidgetStatsSnapshot.self, from: data)
    }

    private func loadAccent() -> String {
        UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier)?
            .string(forKey: ZipWidgetSnapshot.accentStorageKey) ?? "violet"
    }
}

struct ZiplineStatsArenaWidget: Widget {
    static let kind = "ZiplineStatsArenaWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ZipStatsArenaProvider()) { entry in
            ZiplineStatsArenaWidgetView(entry: entry)
        }
        .configurationDisplayName("Stats Arena")
        .description("Your daily challenge, streak, total solves, and best time.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private struct ZiplineStatsArenaWidgetView: View {
    let entry: ZipStatsArenaEntry

    private var todayKey: String { ZipDailyCalendar.dateKey(for: entry.date) }
    private var puzzleNumber: Int { ZipDailyCalendar.puzzleNumber(for: entry.date) }
    private var completed: Bool {
        entry.daily?.dateKey == todayKey && entry.daily?.completedToday == true
    }
    private var boardSize: Int {
        entry.daily?.dateKey == todayKey
            ? (entry.daily?.boardSize ?? ZipDailyCalendar.boardSize(for: entry.date))
            : ZipDailyCalendar.boardSize(for: entry.date)
    }
    private var difficulty: String {
        entry.daily?.dateKey == todayKey
            ? (entry.daily?.difficulty ?? ZipDailyCalendar.difficulty(for: entry.date))
            : ZipDailyCalendar.difficulty(for: entry.date)
    }
    private var streak: Int {
        guard let daily = entry.daily, let lastKey = daily.lastCompletionDateKey else { return 0 }
        let yesterday = ZipDailyCalendar.previousDateKey(before: entry.date)
        return (lastKey == todayKey || lastKey == yesterday) ? daily.currentStreak : 0
    }
    private var accent: Color { (ZipAccent(rawValue: entry.accent) ?? .violet).color }
    private var bestTime: String {
        guard let seconds = entry.stats?.bestTimeSeconds, seconds.isFinite, seconds >= 0 else {
            return "--:--"
        }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("ZIPLINE ARENA", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.66))
                    Text("Daily #\(puzzleNumber)")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(boardSize) × \(boardSize) · \(difficulty)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.68))
                }
                Spacer(minLength: 0)
                Text(completed ? "DONE ✓" : "READY")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(completed ? Color.green : accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background((completed ? Color.green : accent).opacity(0.14), in: Capsule())
            }

            HStack(spacing: 8) {
                statTile(
                    value: "\(streak)",
                    label: "DAY STREAK",
                    symbol: "flame.fill",
                    color: .orange
                )
                statTile(
                    value: "\(entry.stats?.solvedCount ?? 0)",
                    label: "SOLVED",
                    symbol: "checkmark.seal.fill",
                    color: .green
                )
                statTile(
                    value: bestTime,
                    label: "BEST TIME",
                    symbol: "timer",
                    color: accent
                )
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Link(destination: URL(string: "zipline://daily")!) {
                    Label("Daily", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .tint(accent)

                Link(destination: URL(string: "zipline://play")!) {
                    Label("Quick Play", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(accent)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(16)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.11, blue: 0.26), Color(red: 0.055, green: 0.06, blue: 0.13)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func statTile(
        value: String,
        label: String,
        symbol: String,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(value, systemImage: symbol)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

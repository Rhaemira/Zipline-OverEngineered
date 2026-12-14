//
//  ZiplineQuickPlayWidget.swift
//  Compact daily-aware shortcut, matching Android's Quick Play widget.
//

import SwiftUI
import WidgetKit

private nonisolated struct ZipQuickPlayEntry: TimelineEntry {
    let date: Date
    let snapshot: ZipWidgetSnapshot?
    let accent: String
}

private nonisolated struct ZipQuickPlayProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZipQuickPlayEntry {
        ZipQuickPlayEntry(date: .now, snapshot: nil, accent: "violet")
    }

    func getSnapshot(in context: Context, completion: @escaping (ZipQuickPlayEntry) -> Void) {
        completion(ZipQuickPlayEntry(date: .now, snapshot: loadSnapshot(), accent: loadAccent()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZipQuickPlayEntry>) -> Void) {
        let now = Date.now
        let entry = ZipQuickPlayEntry(date: now, snapshot: loadSnapshot(), accent: loadAccent())
        completion(Timeline(entries: [entry], policy: .after(ZipDailyCalendar.nextMidnight(after: now))))
    }

    private func loadSnapshot() -> ZipWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier),
              let data = defaults.data(forKey: ZipWidgetSnapshot.storageKey) else {
            return nil
        }
        return try? JSONDecoder().decode(ZipWidgetSnapshot.self, from: data)
    }

    private func loadAccent() -> String {
        UserDefaults(suiteName: ZipWidgetSnapshot.appGroupIdentifier)?
            .string(forKey: ZipWidgetSnapshot.accentStorageKey) ?? "violet"
    }
}

struct ZiplineQuickPlayWidget: Widget {
    static let kind = "ZiplineQuickPlayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ZipQuickPlayProvider()) { entry in
            ZiplineQuickPlayWidgetView(entry: entry)
        }
        .configurationDisplayName("Quick Play")
        .description("A single tap to today's challenge or your next quick game.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ZiplineQuickPlayWidgetView: View {
    let entry: ZipQuickPlayEntry

    private var todayKey: String { ZipDailyCalendar.dateKey(for: entry.date) }
    private var completed: Bool {
        guard let snapshot = entry.snapshot, snapshot.dateKey == todayKey else { return false }
        return snapshot.completedToday
    }
    private var puzzleNumber: Int { ZipDailyCalendar.puzzleNumber(for: entry.date) }
    private var boardSize: Int {
        entry.snapshot?.dateKey == todayKey
            ? (entry.snapshot?.boardSize ?? ZipDailyCalendar.boardSize(for: entry.date))
            : ZipDailyCalendar.boardSize(for: entry.date)
    }
    private var streak: Int {
        guard let snapshot = entry.snapshot,
              let lastKey = snapshot.lastCompletionDateKey else { return 0 }
        let yesterday = ZipDailyCalendar.previousDateKey(before: entry.date)
        return (lastKey == todayKey || lastKey == yesterday) ? snapshot.currentStreak : 0
    }
    private var accent: Color { (ZipAccent(rawValue: entry.accent) ?? .violet).color }
    private var destination: URL {
        URL(string: completed ? "zipline://play" : "zipline://daily")!
    }

    var body: some View {
        Link(destination: destination) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: completed ? "checkmark.seal.fill" : "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 31, height: 31)
                        .background(accent.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.65))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(completed ? "QUICK PLAY" : "DAILY CHALLENGE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.65))
                    Text("#\(puzzleNumber)")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("\(boardSize) × \(boardSize) · \(completed ? "Daily complete" : "Ready to play")")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(.orange)
                    Text("\(streak)-day streak")
                        .foregroundStyle(.white.opacity(0.86))
                    Spacer()
                    Text(completed ? "PLAY" : "START")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(accent)
                }
                .font(.caption2.weight(.semibold))
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.11, blue: 0.26), Color(red: 0.055, green: 0.06, blue: 0.13)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

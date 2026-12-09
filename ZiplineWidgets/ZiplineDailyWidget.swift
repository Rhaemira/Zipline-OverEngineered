//
//  ZiplineDailyWidget.swift
//  Home Screen and Lock Screen daily challenge widgets.
//

import SwiftUI
import WidgetKit

private nonisolated struct ZipDailyWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: ZipWidgetSnapshot?
    let accent: String
}

private nonisolated struct ZipDailyWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZipDailyWidgetEntry {
        ZipDailyWidgetEntry(date: .now, snapshot: nil, accent: "violet")
    }

    func getSnapshot(in context: Context, completion: @escaping (ZipDailyWidgetEntry) -> Void) {
        completion(ZipDailyWidgetEntry(date: .now, snapshot: loadSnapshot(), accent: loadAccent()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZipDailyWidgetEntry>) -> Void) {
        let now = Date.now
        let entry = ZipDailyWidgetEntry(date: now, snapshot: loadSnapshot(), accent: loadAccent())
        let nextReset = ZipDailyCalendar.nextMidnight(after: now)
        completion(Timeline(entries: [entry], policy: .after(nextReset)))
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

struct ZiplineDailyWidget: Widget {
    static let kind = "ZiplineDailyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ZipDailyWidgetProvider()) { entry in
            ZiplineDailyWidgetView(entry: entry)
        }
        .configurationDisplayName("Daily Zip")
        .description("Your daily route and streak, one tap away.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

private struct ZiplineDailyWidgetView: View {
    let entry: ZipDailyWidgetEntry

    @Environment(\.widgetFamily) private var family

    private var todayKey: String { ZipDailyCalendar.dateKey(for: entry.date) }
    private var puzzleNumber: Int { ZipDailyCalendar.puzzleNumber(for: entry.date) }
    private var boardSize: Int {
        entry.snapshot?.dateKey == todayKey
            ? (entry.snapshot?.boardSize ?? ZipDailyCalendar.boardSize(for: entry.date))
            : ZipDailyCalendar.boardSize(for: entry.date)
    }
    private var difficulty: String {
        entry.snapshot?.dateKey == todayKey
            ? (entry.snapshot?.difficulty ?? ZipDailyCalendar.difficulty(for: entry.date))
            : ZipDailyCalendar.difficulty(for: entry.date)
    }
    private var completed: Bool { entry.snapshot?.lastCompletionDateKey == todayKey }
    private var streak: Int {
        guard let snapshot = entry.snapshot,
              let lastKey = snapshot.lastCompletionDateKey else { return 0 }
        let yesterday = ZipDailyCalendar.previousDateKey(before: entry.date)
        return (lastKey == todayKey || lastKey == yesterday) ? snapshot.currentStreak : 0
    }

    private var accent: Color { (ZipAccent(rawValue: entry.accent) ?? .violet).color }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallWidget
            case .systemMedium:
                mediumWidget
            case .systemLarge:
                largeWidget
            case .accessoryCircular:
                circularWidget
            case .accessoryRectangular:
                rectangularWidget
            case .accessoryInline:
                inlineWidget
            default:
                smallWidget
            }
        }
        .widgetURL(URL(string: "zipline://daily"))
        .containerBackground(for: .widget) {
            if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline {
                AccessoryWidgetBackground()
            } else {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.10, blue: 0.24), Color(red: 0.055, green: 0.06, blue: 0.13)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var smallWidget: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 27, height: 27)
                    .background(accent.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Spacer()
                if completed {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("DAILY ZIP")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.62))
                Text("#\(puzzleNumber)")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }

            Spacer(minLength: 0)

            HStack(spacing: 5) {
                Image(systemName: "flame.fill").foregroundStyle(.orange)
                Text("\(streak) day streak")
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.system(size: 10, weight: .semibold, design: .rounded))
        }
        .padding(14)
    }

    private var mediumWidget: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        .foregroundStyle(.white)
                    Text("ZIPLINE DAILY")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.7))
                }

                Text("Puzzle #\(puzzleNumber)")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("\(boardSize) × \(boardSize)  ·  \(difficulty)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.68))

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    Image(systemName: completed ? "checkmark.circle.fill" : "flame.fill")
                        .foregroundStyle(completed ? .green : .orange)
                    Text(completed ? "Today's route complete" : "\(streak)-day streak · Play now")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
            WidgetRouteMark(accent: accent)
                .frame(width: 112, height: 112)
                .padding(5)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .padding(16)
    }

    private var largeWidget: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("ZIPLINE DAILY", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Puzzle #\(puzzleNumber)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("\(boardSize) × \(boardSize)  ·  \(difficulty)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
                WidgetRouteMark(accent: accent)
                    .frame(width: 136, height: 136)
                    .padding(5)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            HStack(spacing: 10) {
                largeStat(value: "\(streak)", label: "CURRENT STREAK", symbol: "flame.fill", color: .orange)
                largeStat(value: "\(entry.snapshot?.longestStreak ?? 0)", label: "BEST STREAK", symbol: "trophy.fill", color: .yellow)
                largeStat(value: "\(entry.snapshot?.completionCount ?? 0)", label: "COMPLETED", symbol: "checkmark.seal.fill", color: .green)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("STREAK MOMENTUM")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    Text("\(min(streak, 7)) / 7 DAYS")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                }
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { day in
                        Capsule()
                            .fill(day < min(streak, 7) ? accent : .white.opacity(0.12))
                            .frame(height: 7)
                    }
                }
                Text(completed ? "Today's route is complete. Your next puzzle arrives at midnight Pacific." : "One route a day keeps the streak alive.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
            }
        }
        .padding(18)
    }

    private func largeStat(value: String, label: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(value, systemImage: symbol)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.55)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var circularWidget: some View {
        Gauge(value: Double(min(streak, 7)), in: 0...7) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text("\(streak)")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .monospacedDigit()
        }
        .gaugeStyle(.accessoryCircular)
        .widgetLabel {
            Text(completed ? "Daily complete" : "Day streak")
        }
    }

    private var rectangularWidget: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                Text("DAILY ZIP")
                    .tracking(0.8)
            }
            .font(.system(size: 9, weight: .bold, design: .rounded))
            Text("Puzzle #\(puzzleNumber) · \(boardSize)×\(boardSize)")
                .font(.headline.weight(.bold))
                .lineLimit(1)
            Text(completed ? "Completed today" : "\(streak)-day streak · Tap to play")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var inlineWidget: some View {
        Label("Zipline · #\(puzzleNumber)", systemImage: completed ? "checkmark.seal.fill" : "point.topleft.down.curvedto.point.bottomright.up")
    }
}

private struct WidgetRouteMark: View {
    let accent: Color

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let count = 5
            let inset = side * 0.09
            let cell = (side - inset * 2) / CGFloat(count)

            ZStack {
                ForEach(0..<(count * count), id: \.self) { index in
                    let row = index / count
                    let column = index % count
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(.white.opacity(0.075))
                        .frame(width: cell - 3, height: cell - 3)
                        .position(
                            x: inset + CGFloat(column) * cell + cell / 2,
                            y: inset + CGFloat(row) * cell + cell / 2
                        )
                }

                Path { path in
                    let route: [(Int, Int)] = [
                        (0, 0), (0, 1), (1, 1), (2, 1), (2, 2),
                        (1, 2), (1, 3), (1, 4), (2, 4), (3, 4),
                        (3, 3), (4, 3), (4, 2), (4, 1), (3, 1), (3, 0), (4, 0)
                    ]
                    for (index, point) in route.enumerated() {
                        let position = CGPoint(
                            x: inset + CGFloat(point.1) * cell + cell / 2,
                            y: inset + CGFloat(point.0) * cell + cell / 2
                        )
                        if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
                    }
                }
                .stroke(accentGradient, style: StrokeStyle(lineWidth: max(2.5, cell * 0.19), lineCap: .round, lineJoin: .round))
            }
        }
    }

    private var accentGradient: LinearGradient {
        LinearGradient(colors: [accent.opacity(0.94), Color(red: 0.40, green: 0.78, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

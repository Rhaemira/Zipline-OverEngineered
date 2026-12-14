//
//  ZiplineHomeView.swift
//  Zipline
//

import Foundation
import SwiftUI
import UIKit

private enum BoardCreationRoute: String, Identifiable {
    case manual
    case photo

    var id: String { rawValue }
}

struct ZiplineHomeView: View {

    @Bindable var model: ZipGameModel

    @EnvironmentObject private var settings: ZipSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var creationRoute: BoardCreationRoute?
    @State private var showNewPuzzleSheet = false
    @State private var showSettings = false
    @State private var showDailyChallenge = false
    @State private var confirmNewPuzzle = false
    @State private var confirmSolve = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                statusRow
                dailyChallengeShortcut

                Spacer(minLength: 0)

                ZipBoardView(model: model)
                    .frame(maxWidth: 560)

                hintBanner

                Spacer(minLength: 0)

                actionDock
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background)
            .navigationTitle("Zipline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 27, height: 27)
                            .background(
                                LinearGradient(
                                    colors: [settings.accent.lightColor, settings.accent.color],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        Text("Zipline")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                    }
                    .accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            creationRoute = .manual
                        } label: {
                            Label("Enter a board", systemImage: "square.grid.3x3")
                        }

                        Button {
                            creationRoute = .photo
                        } label: {
                            Label("Scan a puzzle screenshot", systemImage: "viewfinder")
                        }

                        Divider()

                        Link(destination: URL(string: "https://www.linkedin.com/games/zip")!) {
                            Label("Open LinkedIn Daily Zip", systemImage: "arrow.up.right.square")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Create a board")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showDailyChallenge = true
                    } label: {
                        Image(systemName: "calendar.badge.clock")
                    }
                    .accessibilityLabel("Daily Challenge")

                    Button {
                        showNewPuzzleSheet = true
                    } label: {
                        Label("New", systemImage: "sparkles")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(model.isGenerating)

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .overlay {
                if model.isGenerating {
                    generatingOverlay
                }
            }
            .sheet(isPresented: $showNewPuzzleSheet) {
                newPuzzleSheet
                    .presentationDetents([.height(340)])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $creationRoute) { route in
                Group {
                    switch route {
                    case .manual:
                        NavigationStack {
                            ZipBoardEditorView(showsCancel: true) { puzzle in
                                model.loadCustomPuzzle(puzzle)
                                self.creationRoute = nil
                            }
                        }

                    case .photo:
                        ZipBoardImportView { puzzle in
                            model.loadCustomPuzzle(puzzle)
                            self.creationRoute = nil
                        }
                    }
                }
                .environmentObject(settings)
                .zipThemed(settings)
            }
            .sheet(isPresented: $showDailyChallenge) {
                ZipDailyChallengeView(model: model)
                    .environmentObject(settings)
                    .zipThemed(settings)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSettings) {
                ZipSettingsView(stats: model.stats)
                    .environmentObject(settings)
                    .zipThemed(settings)
            }
            .sheet(isPresented: $model.showCompletion) {
                if let result = model.lastResult {
                    ZipCompletionView(
                        result: result,
                        dailyStreak: model.dailyChallenges.currentStreak,
                        dailyBestStreak: model.dailyChallenges.longestStreak,
                        onNewPuzzle: {
                            model.showCompletion = false
                            model.generateNewPuzzle()
                        },
                        onClose: {
                            model.showCompletion = false
                        }
                    )
                    .environmentObject(settings)
                    .zipThemed(settings)
                    .presentationDetents([.height(470), .large])
                }
            }
            .alert(
                "Zipline",
                isPresented: Binding(
                    get: { model.errorMessage != nil },
                    set: { if !$0 { model.errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {
                    model.errorMessage = nil
                }
            } message: {
                Text(model.errorMessage ?? "")
            }
            .confirmationDialog(
                "Start a new puzzle?",
                isPresented: $confirmNewPuzzle,
                titleVisibility: .visible
            ) {
                Button("New puzzle", role: .destructive) {
                    showNewPuzzleSheet = false
                    model.generateNewPuzzle()
                }
                Button("Keep playing", role: .cancel) {}
            } message: {
                Text("Your progress on this puzzle will be lost.")
            }
            .confirmationDialog(
                "Reveal the solution?",
                isPresented: $confirmSolve,
                titleVisibility: .visible
            ) {
                Button("Reveal solution", role: .destructive) {
                    model.toggleSolution()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Peeking at the route disqualifies this solve from setting a best time.")
            }
            .task {
                await model.dailyChallenges.loadToday()
                while !Task.isCancelled {
                    let nextReset = ZipDailyCalendar.nextMidnight(after: .now)
                    let delay = max(1, nextReset.timeIntervalSinceNow + 1)
                    do {
                        try await Task.sleep(for: .seconds(delay))
                    } catch {
                        return
                    }
                    await model.dailyChallenges.loadToday()
                }
            }
            .onAppear {
                model.updateAccent(settings.accent)
                model.setLiveActivityEnabled(settings.liveActivityEnabled)
                ZipWidgetBridge.publishAccent(settings.accent)
                if UserDefaults.standard.bool(forKey: ZipReminderScheduler.pendingOpenKey) {
                    UserDefaults.standard.set(false, forKey: ZipReminderScheduler.pendingOpenKey)
                    showDailyChallenge = true
                }
            }
            .onChange(of: settings.accent) { _, newValue in
                model.updateAccent(newValue)
                ZipWidgetBridge.publishAccent(newValue)
            }
            .onChange(of: settings.liveActivityEnabled) { _, enabled in
                model.setLiveActivityEnabled(enabled)
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                Task { await model.dailyChallenges.loadToday() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ziplineOpenDailyChallenge)) { _ in
                UserDefaults.standard.set(false, forKey: ZipReminderScheduler.pendingOpenKey)
                showDailyChallenge = true
            }
            .onOpenURL { url in
                guard url.scheme == "zipline" else { return }

                switch url.host ?? "" {
                case "daily":
                    showDailyChallenge = true
                case "play":
                    showDailyChallenge = false
                    showSettings = false
                    showNewPuzzleSheet = false
                    creationRoute = nil
                    if model.isComplete {
                        model.generateNewPuzzle()
                    }
                default:
                    break
                }
            }
        }
    }

    // MARK: - Daily Challenge Shortcut

    private var dailyChallengeShortcut: some View {
        Button {
            showDailyChallenge = true
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(LinearGradient(
                            colors: [settings.accent.lightColor, settings.accent.color],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                    Image(systemName: model.dailyChallenges.completedToday ? "checkmark.seal.fill" : "calendar.badge.clock")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, value: model.dailyChallenges.completedToday)
                }
                .frame(width: 46, height: 46)
                .shadow(color: settings.accent.color.opacity(0.24), radius: 8, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("DAILY CHALLENGE")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(settings.accent.color)
                        if let challenge = model.dailyChallenges.today {
                            Text("#\(challenge.number)")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(model.dailyChallenges.completedToday ? "Today's route is complete" : "A fresh route is waiting")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(model.dailyChallenges.today.map { "\($0.puzzle.size) × \($0.puzzle.size) · \($0.puzzle.difficulty?.rawValue ?? "Daily")" } ?? "New puzzle every day")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                VStack(spacing: 3) {
                    if model.dailyChallenges.currentStreak > 0 {
                        Label("\(model.dailyChallenges.currentStreak)", systemImage: "flame.fill")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(settings.accent.color)
                    }
                    Text("PLAY")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 34)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .fill(settings.accent.color.opacity(colorScheme == .dark ? 0.10 : 0.045))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(settings.accent.color.opacity(0.17), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        }
        .buttonStyle(ZipPressStyle())
        .accessibilityHint("Opens the daily puzzle, streak, achievements, and archive")
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)

            RadialGradient(
                colors: [settings.accent.color.opacity(colorScheme == .dark ? 0.16 : 0.09), .clear],
                center: .topLeading,
                startRadius: 12,
                endRadius: 520
            )

            LinearGradient(
                colors: [
                    settings.accent.color.opacity(colorScheme == .dark ? 0.24 : 0.14),
                    .clear
                ],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Status HUD

    private var statusRow: some View {
        HStack(spacing: 14) {
            Button {
                model.togglePause()
            } label: {
                timerPill
            }
            .buttonStyle(.plain)
            .disabled(!model.hasStarted || model.isComplete || model.isShowingSolution)
            .accessibilityHint("Pauses or resumes the timer")

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(model.game.path.count) / \(model.puzzle.cellCount)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    .contentTransition(.numericText())

                    if !model.isComplete && !model.isShowingSolution {
                        Text("· Next #\(min(model.game.nextCheckpoint, model.puzzle.checkpoints.count))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(settings.accent.color)
                    }

                    Spacer()

                    Text(model.puzzleDescription)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: model.progress)
                    .tint(model.isComplete ? .green : settings.accent.color)
                    .animation(.snappy(duration: 0.24), value: model.progress)
            }
        }
        .padding(12)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.48), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var timerPill: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
            HStack(spacing: 7) {
                Image(systemName: model.isPaused ? "play.fill" : "stopwatch")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(settings.accent.color)
                    .frame(width: 16)

                Text(ZipGameModel.format(model.elapsed(at: timeline.date)))
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Hint & Solution Banner

    @ViewBuilder
    private var hintBanner: some View {
        if model.isShowingSolution {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    if model.isSolvingSolution {
                        ProgressView()
                            .controlSize(.small)
                        Text("Solving puzzle…")
                            .font(.subheadline.weight(.medium))
                    } else if let metrics = model.solveMetrics {
                        Image(systemName: metrics.mode == .parallel ? "bolt.fill" : "clock.arrow.circlepath")
                            .foregroundStyle(settings.accent.color)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(metrics.mode.rawValue) (\(metrics.workerCount) \(metrics.workerCount == 1 ? "worker" : "workers")) · \(metrics.formattedDuration)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()

                            Text("\(metrics.nodesExplored) nodes explored")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    Spacer(minLength: 4)

                    if model.canReplaySolution {
                        Button {
                            model.replaySolution()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.caption.weight(.bold))
                                .padding(7)
                                .background(settings.accent.color.opacity(0.13), in: Circle())
                                .foregroundStyle(settings.accent.color)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Replay solution")
                    }

                    Button {
                        model.solutionSpeed = model.solutionSpeed.next
                    } label: {
                        Text(model.solutionSpeed.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(settings.accent.color.opacity(0.16), in: Capsule())
                            .foregroundStyle(settings.accent.color)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Playback speed \(model.solutionSpeed.rawValue)")
                }

                if let metrics = model.solveMetrics, !metrics.workerTraces.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(metrics.workerTraces, id: \.workerIndex) { trace in
                                let tint = trace.isWinner
                                    ? settings.accent.color
                                    : Color(
                                        hue: Double(trace.workerIndex % 8) / 8.0,
                                        saturation: 0.72,
                                        brightness: 0.92
                                    )

                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(tint)
                                        .frame(width: 7, height: 7)
                                    Text("W\(trace.workerIndex + 1) · \(trace.nodesExplored)")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    if trace.isWinner {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                }
                                .foregroundStyle(tint)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(tint.opacity(0.11), in: Capsule())
                                .accessibilityLabel(
                                    "Worker \(trace.workerIndex + 1), \(trace.nodesExplored) nodes\(trace.isWinner ? ", winning worker" : "")"
                                )
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        } else if let hint = model.hint {
            HStack(spacing: 10) {
                Image(systemName: hint.kind == .rewind ? "exclamationmark.triangle.fill" : "lightbulb.fill")
                    .foregroundStyle(hint.kind == .rewind ? Color.orange : Color.yellow)

                Text(hint.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 6)

                if hint.rewindLength != nil {
                    Button("Rewind") {
                        model.applyHintRewind()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button {
                    model.dismissHint()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss hint")
            }
            .padding(12)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Action Dock

    private var actionDock: some View {
        VStack(spacing: 10) {
            // Primary tactical aids
            HStack(spacing: 10) {
                primaryActionButton(
                    title: "Undo",
                    icon: "arrow.uturn.backward"
                ) {
                    model.undo()
                }
                .disabled(!model.canUndo)

                primaryActionButton(
                    title: model.isComputingHint ? "Thinking…" : "Hint",
                    icon: model.isComputingHint ? "hourglass" : "lightbulb"
                ) {
                    model.requestHint()
                }
                .disabled(!model.canPlay || model.isComputingHint)
            }

            // Secondary session controls
            HStack(spacing: 10) {
                secondaryActionButton(
                    title: "Restart",
                    icon: "arrow.counterclockwise"
                ) {
                    model.reset()
                }
                .disabled(!model.hasStarted && !model.isShowingSolution)

                if model.isShowingSolution {
                    secondaryActionButton(
                        title: "Hide Solution",
                        icon: "eye.slash"
                    ) {
                        model.toggleSolution()
                    }
                    .disabled(model.isGenerating)
                } else {
                    Menu {
                        Button {
                            model.revealSolution(mode: .parallel)
                        } label: {
                            Label(
                                "Solve in Parallel (\(ZipWorkerPool.workerCount) workers)",
                                systemImage: "bolt.fill"
                            )
                        }

                        Button {
                            model.revealSolution(mode: .sequential)
                        } label: {
                            Label(
                                "Solve Sequentially (1 worker)",
                                systemImage: "clock.arrow.circlepath"
                            )
                        }

                        Menu {
                            ForEach(ZipSolutionSpeed.allCases) { speed in
                                Button {
                                    model.solutionSpeed = speed
                                } label: {
                                    if model.solutionSpeed == speed {
                                        Label(speed.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(speed.rawValue)
                                    }
                                }
                            }
                        } label: {
                            Label(
                                "Playback Speed: \(model.solutionSpeed.rawValue)",
                                systemImage: "gauge"
                            )
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "wand.and.stars")
                                .font(.caption.weight(.semibold))
                            Text("Reveal Solution")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground).opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .disabled(model.isGenerating)
                }
            }
        }
        .padding(10)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.48), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .animation(.snappy(duration: 0.28), value: model.hint)
        .animation(.snappy(duration: 0.28), value: model.isComplete)
    }

    private func primaryActionButton(
        title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(ZipPressStyle())
    }

    private func secondaryActionButton(
        title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground).opacity(0.65),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(ZipPressStyle())
    }

    // MARK: - New Puzzle Sheet

    private var newPuzzleSheet: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Grid size")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker("Board size", selection: $model.boardSize) {
                        ForEach(4...8, id: \.self) { size in
                            Text("\(size)×\(size)").tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Difficulty")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker("Difficulty", selection: $model.difficulty) {
                        ForEach(ZipDifficulty.allCases, id: \.self) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Toggle(isOn: $model.wallsEnabled) {
                    Label("Include walls", systemImage: "rectangle.split.2x1")
                        .font(.subheadline.weight(.medium))
                }
                .padding(.vertical, 4)

                Spacer(minLength: 0)

                Button {
                    if model.hasStarted && !model.isComplete {
                        confirmNewPuzzle = true
                    } else {
                        showNewPuzzleSheet = false
                        model.generateNewPuzzle()
                    }
                } label: {
                    Label("Generate Puzzle", systemImage: "sparkles")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(20)
            .navigationTitle("New Puzzle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { showNewPuzzleSheet = false }
                }
            }
        }
    }

    // MARK: - Loading

    private var generatingOverlay: some View {
        ZStack {
            Color.black.opacity(0.14)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)

                Text("Creating your puzzle…")
                    .font(.subheadline.weight(.medium))
            }
            .padding(24)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 20)
            )
        }
        .transition(.opacity)
    }
}


/// A restrained press response for the compact game controls.
private struct ZipPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

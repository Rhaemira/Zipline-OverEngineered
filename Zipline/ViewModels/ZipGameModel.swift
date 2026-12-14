//
//  ZipGameModel.swift
//  Zipline
//

import Foundation
import Observation

/// Explicit lifecycle state for the active puzzle session.
enum ZipSessionPhase: Equatable {
    case generating
    case ready
    case playing
    case paused
    case peekingSolution
    case completed
}

/// Playback speed when animating a solved route onto the board.
enum ZipSolutionSpeed: String, CaseIterable, Identifiable {
    case slow = "0.5×"
    case normal = "1×"
    case fast = "2×"
    case turbo = "4×"
    case instant = "Instant"

    var id: String { rawValue }

    var stepNanoseconds: UInt64 {
        switch self {
        case .slow: return 110_000_000
        case .normal: return 55_000_000
        case .fast: return 28_000_000
        case .turbo: return 14_000_000
        case .instant: return 0
        }
    }

    var next: ZipSolutionSpeed {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .normal }
        return all[(idx + 1) % all.count]
    }
}

/// What the completion sheet shows.
struct ZipResult: Identifiable, Equatable {
    let id = UUID()
    let time: TimeInterval
    let hintsUsed: Int
    let usedSolution: Bool
    let isNewBest: Bool
    let bestTime: TimeInterval?
    let isCustom: Bool
    let isDaily: Bool
    let dailyDateKey: String?
}

@MainActor
@Observable
final class ZipGameModel {

    // MARK: State

    private(set) var puzzle: ZipPuzzle
    private(set) var game: ZipGame
    private(set) var phase: ZipSessionPhase = .ready

    private(set) var isComputingHint = false
    private(set) var hint: ZipHint?
    private(set) var hintsUsed = 0
    private(set) var rejectionCount = 0
    private(set) var usedSolution = false

    var solutionSpeed: ZipSolutionSpeed = .normal
    private(set) var isSolvingSolution = false
    private(set) var solveMetrics: ZipSolveMetrics?
    private(set) var revealedRoute: [GridPoint] = []
    private(set) var cachedSolutionRoute: [GridPoint] = []
    private(set) var workerTraceStartedAt: Date?
    private(set) var liveActivityEnabled = true

    var lastResult: ZipResult?
    var showCompletion = false
    var errorMessage: String?

    // Options for the *next* generated puzzle.
    var boardSize = 6
    var difficulty: ZipDifficulty = .medium
    var wallsEnabled = true

    // MARK: Timer

    private(set) var accumulated: TimeInterval = 0
    private(set) var runningSince: Date?

    // MARK: Collaborators

    let stats = ZipStatsStore()
    let dailyChallenges = ZipDailyChallengeStore()

    private(set) var activeDailyDateKey: String?

    @ObservationIgnored
    private var currentAccent: ZipAccent = .violet

    @ObservationIgnored
    private let liveActivity = ZipLiveActivityController()

    @ObservationIgnored
    private var hintTask: Task<Void, Never>?

    @ObservationIgnored
    private var hintClearTask: Task<Void, Never>?

    @ObservationIgnored
    private var solutionTask: Task<Void, Never>?

    // MARK: Init

    init() {
        let initialPuzzle = ZipPuzzle.generate()
        puzzle = initialPuzzle
        game = ZipGame(puzzle: initialPuzzle)
        phase = .ready
    }

    // MARK: Derived state

    var isGenerating: Bool { phase == .generating }
    var isPaused: Bool { phase == .paused }
    var isShowingSolution: Bool { phase == .peekingSolution }
    var isComplete: Bool { phase == .completed || game.isComplete }

    var progress: Double { game.progress }

    var hasStarted: Bool { !game.path.isEmpty }

    var canPlay: Bool {
        phase == .ready || phase == .playing
    }

    var canUndo: Bool {
        phase == .playing && !game.path.isEmpty
    }

    var displayedRoute: [GridPoint] {
        phase == .peekingSolution ? revealedRoute : game.path
    }

    var canReplaySolution: Bool {
        phase == .peekingSolution && !isSolvingSolution && !cachedSolutionRoute.isEmpty
    }

    var puzzleDescription: String {
        if activeDailyDateKey != nil {
            return "Daily · \(puzzle.size)×\(puzzle.size)"
        }
        let label = puzzle.difficulty?.rawValue ?? "Custom"
        return "\(puzzle.size)×\(puzzle.size) · \(label)"
    }

    func elapsed(at date: Date = Date.now) -> TimeInterval {
        let running = runningSince.map { date.timeIntervalSince($0) } ?? 0
        return max(0, accumulated + running)
    }

    nonisolated static func format(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }

    // MARK: - Gameplay

    func touchBegan(at point: GridPoint) {
        guard canPlay else { return }

        if game.path.last == point {
            return
        }

        if game.isVisited(point) {
            if game.rewind(to: point) {
                afterRouteShortened()
            }
            return
        }

        move(to: point)
    }

    @discardableResult
    func move(to point: GridPoint) -> MoveResult {
        guard canPlay else { return .rejected }

        let head = game.path.last
        let result = game.move(to: point)

        switch result {
        case .accepted, .backtracked:
            clearHint()
            if game.path.isEmpty {
                phase = .ready
                resetClock()
                liveActivity.endNow()
            } else {
                phase = .playing
                startTimer()
                syncLiveActivity()
            }

        case .completed:
            clearHint()
            phase = .completed
            finishGame()

        case .rejected:
            if let head,
               head.isAdjacent(to: point),
               !game.isVisited(point) {
                rejectionCount += 1
            }
        }

        return result
    }

    func undo() {
        guard canUndo else { return }
        game.undo()
        afterRouteShortened()
    }

    func rewind(toLength length: Int) {
        guard canPlay else { return }
        game.truncate(toLength: length)
        afterRouteShortened()
    }

    func reset() {
        resetSession()
        game.reset()
        phase = .ready
    }

    private func afterRouteShortened() {
        clearHint()

        if game.path.isEmpty {
            phase = .ready
            resetClock()
            liveActivity.endNow()
        } else {
            phase = .playing
            syncLiveActivity()
        }
    }

    // MARK: - Pause / solution

    func togglePause() {
        switch phase {
        case .playing where hasStarted:
            freezeClock()
            phase = .paused
            clearHint()
            syncLiveActivity()

        case .paused:
            phase = .playing
            startTimer()
            syncLiveActivity()

        default:
            break
        }
    }

    func toggleSolution() {
        guard phase != .generating else { return }

        if phase == .peekingSolution {
            clearSolutionPlayback()
            if game.isComplete {
                phase = .completed
            } else if hasStarted {
                phase = .playing
                startTimer()
            } else {
                phase = .ready
            }
            syncLiveActivity()
        } else {
            revealSolution(mode: .parallel)
        }
    }

    func revealSolution(mode: ZipSolveMode) {
        guard phase != .generating else { return }

        usedSolution = true
        freezeClock()
        clearHint()
        clearSolutionPlayback()

        phase = .peekingSolution
        isSolvingSolution = true
        revealedRoute = []
        solveMetrics = nil
        syncLiveActivity()

        let snapshotPuzzle = puzzle

        solutionTask = Task {
            do {
                let solverTask = Task.detached(priority: .userInitiated) {
                    switch mode {
                    case .parallel:
                        return try await ZipSolver.solveParallel(
                            size: snapshotPuzzle.size,
                            checkpoints: snapshotPuzzle.checkpoints,
                            walls: snapshotPuzzle.walls
                        )
                    case .sequential:
                        return try ZipSolver.solveSequential(
                            size: snapshotPuzzle.size,
                            checkpoints: snapshotPuzzle.checkpoints,
                            walls: snapshotPuzzle.walls
                        )
                    }
                }

                let (solution, metrics): ([GridPoint], ZipSolveMetrics) = try await withTaskCancellationHandler {
                    try await solverTask.value
                } onCancel: {
                    solverTask.cancel()
                }

                guard !Task.isCancelled, phase == .peekingSolution else { return }

                isSolvingSolution = false
                solveMetrics = metrics
                cachedSolutionRoute = solution
                await playSolution(solution)
            } catch {
                guard !Task.isCancelled else { return }
                isSolvingSolution = false
                cachedSolutionRoute = snapshotPuzzle.solution
                revealedRoute = snapshotPuzzle.solution
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Replays the already-computed winning route without running the solver again.
    func replaySolution() {
        guard canReplaySolution else { return }

        solutionTask?.cancel()
        let route = cachedSolutionRoute
        revealedRoute = []
        solutionTask = Task {
            await playSolution(route)
        }
    }

    private func playSolution(_ solution: [GridPoint]) async {
        guard !solution.isEmpty else { return }

        guard !Task.isCancelled, phase == .peekingSolution else { return }

        guard solutionSpeed != .instant else {
            workerTraceStartedAt = nil
            revealedRoute = solution
            return
        }

        // The Canvas owns visual pacing; this task only keeps the timeline
        // alive for the duration of the race/reveal and then lets it go idle.
        workerTraceStartedAt = .now
        revealedRoute = solution

        let step = Double(solutionSpeed.stepNanoseconds)
        let cellsPerSecond = step > 0 ? 1_000_000_000 / step : 0
        let traces = solveMetrics?.workerTraces ?? []
        let animationDuration: Double
        if let maxFrames = traces.map({ $0.frames.count }).max(), maxFrames > 0 {
            let race = Double(max(2, maxFrames)) / max(0.001, cellsPerSecond * 1.15)
            animationDuration = race + (1.0 / 2.4)
        } else {
            animationDuration = Double(max(0, solution.count - 1)) /
                max(0.001, cellsPerSecond)
        }

        let nanoseconds = UInt64(max(0, animationDuration) * 1_000_000_000)
        if nanoseconds > 0 {
            try? await Task.sleep(nanoseconds: nanoseconds)
        }

        guard !Task.isCancelled, phase == .peekingSolution else { return }
        workerTraceStartedAt = nil
    }

    private func clearSolutionPlayback() {
        solutionTask?.cancel()
        solutionTask = nil
        isSolvingSolution = false
        solveMetrics = nil
        revealedRoute = []
        cachedSolutionRoute = []
        workerTraceStartedAt = nil
    }

    // MARK: - Hints

    func requestHint() {
        guard canPlay, !isComputingHint else { return }

        isComputingHint = true
        hintTask?.cancel()

        let snapshotPuzzle = puzzle
        let snapshotPath = game.path

        hintTask = Task {
            let computation = Task.detached(priority: .userInitiated) {
                ZipHintEngine.makeHint(
                    puzzle: snapshotPuzzle,
                    path: snapshotPath,
                    isCancelled: { Task.isCancelled }
                )
            }

            let result = await withTaskCancellationHandler {
                await computation.value
            } onCancel: {
                computation.cancel()
            }

            guard !Task.isCancelled else { return }
            isComputingHint = false

            guard canPlay,
                  game.path == snapshotPath,
                  puzzle == snapshotPuzzle else {
                return
            }

            if result.kind != .start {
                hintsUsed += 1
            }

            present(result)
        }
    }

    func applyHintRewind() {
        guard let length = hint?.rewindLength else { return }
        rewind(toLength: length)
    }

    func dismissHint() {
        clearHint()
    }

    private func present(_ newHint: ZipHint) {
        hintClearTask?.cancel()
        hint = newHint

        let lifetime: Double = newHint.kind == .rewind ? 12 : 6

        hintClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(lifetime))
            guard !Task.isCancelled else { return }
            self?.hint = nil
        }
    }

    private func clearHint() {
        hintTask?.cancel()
        hintTask = nil
        isComputingHint = false

        hintClearTask?.cancel()
        hintClearTask = nil

        if hint != nil {
            hint = nil
        }
    }

    // MARK: - Configuration

    func updateAccent(_ newAccent: ZipAccent) {
        guard currentAccent != newAccent else { return }
        currentAccent = newAccent

        if hasStarted, !isComplete {
            syncLiveActivity()
        }
    }

    func setLiveActivityEnabled(_ enabled: Bool) {
        guard liveActivityEnabled != enabled else { return }
        liveActivityEnabled = enabled

        if enabled {
            syncLiveActivity()
        } else {
            liveActivity.endNow()
        }
    }

    // MARK: - Puzzle generation

    func generateNewPuzzle() {
        guard phase != .generating else { return }
        activeDailyDateKey = nil

        resetSession()
        phase = .generating
        errorMessage = nil

        let size = boardSize
        let selectedDifficulty = difficulty
        let shouldHaveWalls = wallsEnabled

        Task {
            let generated = await Task.detached(priority: .userInitiated) {
                ZipPuzzle.generate(
                    size: size,
                    difficulty: selectedDifficulty,
                    wallsEnabled: shouldHaveWalls
                )
            }.value

            puzzle = generated
            game = ZipGame(puzzle: generated)
            phase = .ready
        }
    }

    func loadDailyChallenge(_ challenge: ZipDailyChallenge) {
        resetSession()
        activeDailyDateKey = challenge.dateKey
        puzzle = challenge.puzzle
        game = ZipGame(puzzle: challenge.puzzle)
        boardSize = challenge.puzzle.size
        difficulty = challenge.puzzle.difficulty ?? .medium
        wallsEnabled = !challenge.puzzle.walls.isEmpty
        phase = .ready
    }

    func loadCustomPuzzle(_ puzzle: ZipPuzzle) {
        activeDailyDateKey = nil
        resetSession()

        self.puzzle = puzzle
        game = ZipGame(puzzle: puzzle)
        boardSize = puzzle.size
        phase = .ready
    }

    // MARK: - Session

    private func resetSession() {
        resetClock()
        clearHint()
        clearSolutionPlayback()

        hintsUsed = 0
        usedSolution = false
        showCompletion = false
        lastResult = nil

        liveActivity.endNow()
    }

    private func finishGame() {
        freezeClock()

        let time = accumulated
        let eligible = hintsUsed == 0 && !usedSolution

        var isNewBest = false
        var best: TimeInterval?

        if let level = puzzle.difficulty {
            let outcome = stats.recordCompletion(
                size: puzzle.size,
                difficulty: level,
                hasWalls: !puzzle.walls.isEmpty,
                time: time,
                isEligibleForBest: eligible
            )

            isNewBest = outcome.isNewBest
            best = outcome.best
        }

        if let dailyKey = activeDailyDateKey {
            dailyChallenges.recordCompletion(
                dateKey: dailyKey,
                elapsed: time,
                hintsUsed: hintsUsed,
                usedSolution: usedSolution
            )
        }

        lastResult = ZipResult(
            time: time,
            hintsUsed: hintsUsed,
            usedSolution: usedSolution,
            isNewBest: isNewBest,
            bestTime: best,
            isCustom: puzzle.difficulty == nil,
            isDaily: activeDailyDateKey != nil,
            dailyDateKey: activeDailyDateKey
        )

        showCompletion = true

        liveActivity.finish(
            state: activityState(),
            dismissAfter: 15
        )
    }

    // MARK: - Clock

    private func startTimer() {
        guard runningSince == nil, phase == .playing, !game.path.isEmpty else {
            return
        }
        runningSince = Date.now
    }

    private func freezeClock() {
        guard let start = runningSince else { return }
        accumulated += Date.now.timeIntervalSince(start)
        runningSince = nil
    }

    private func resetClock() {
        accumulated = 0
        runningSince = nil
    }

    // MARK: - Live Activity

    private func activityAttributes() -> ZiplineActivityAttributes {
        ZiplineActivityAttributes(
            boardSize: puzzle.size,
            difficulty: activeDailyDateKey != nil ? "Daily" : (puzzle.difficulty?.rawValue ?? "Custom")
        )
    }

    private func activityState() -> ZiplineActivityAttributes.ContentState {
        let now = Date.now
        let isRunning = runningSince != nil

        let status: ZiplineActivityAttributes.ContentState.Status =
            phase == .completed ? .solved : (isRunning ? .running : .paused)

        return ZiplineActivityAttributes.ContentState(
            timerStart: now.addingTimeInterval(-elapsed(at: now)),
            frozenAt: isRunning ? nil : now,
            filledCells: game.path.count,
            totalCells: puzzle.cellCount,
            status: status,
            accent: currentAccent.rawValue
        )
    }

    private func syncLiveActivity() {
        guard liveActivityEnabled, hasStarted, phase != .completed else { return }

        liveActivity.sync(
            attributes: activityAttributes(),
            state: activityState()
        )
    }
}

//
//  ZipLiveActivityController.swift
//  Zipline
//

import ActivityKit
import Foundation

@MainActor
final class ZipLiveActivityController {

    private var activity: Activity<ZiplineActivityAttributes>?
    private var updateTask: Task<Void, Never>?
    private var lastSyncedState: ZiplineActivityAttributes.ContentState?

    private static var didEndStaleActivities = false

    init() {
        endStaleActivitiesOnce()
    }

    private var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func sync(
        attributes: ZiplineActivityAttributes,
        state: ZiplineActivityAttributes.ContentState
    ) {
        guard isAvailable else { return }

        if let activity {
            guard lastSyncedState != state else { return }
            lastSyncedState = state

            updateTask?.cancel()
            let content = ActivityContent(state: state, staleDate: nil)
            updateTask = Task {
                await activity.update(content)
            }
            return
        }

        do {
            let content = ActivityContent(state: state, staleDate: nil)
            activity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            lastSyncedState = state
        } catch {
            activity = nil
            lastSyncedState = nil
        }
    }

    func finish(
        state: ZiplineActivityAttributes.ContentState,
        dismissAfter seconds: TimeInterval
    ) {
        updateTask?.cancel()
        updateTask = nil
        lastSyncedState = nil

        guard let activity else { return }
        self.activity = nil

        let content = ActivityContent(state: state, staleDate: nil)

        Task {
            await activity.end(
                content,
                dismissalPolicy: .after(Date.now.addingTimeInterval(seconds))
            )
        }
    }

    func endNow() {
        updateTask?.cancel()
        updateTask = nil
        lastSyncedState = nil

        guard let activity else { return }
        self.activity = nil

        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func endStaleActivitiesOnce() {
        guard !Self.didEndStaleActivities else { return }
        Self.didEndStaleActivities = true

        Task {
            for leftover in Activity<ZiplineActivityAttributes>.activities {
                await leftover.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

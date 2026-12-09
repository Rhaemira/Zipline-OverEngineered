//
//  ZipWorkerPool.swift
//  Zipline
//
//  Bounded Swift Concurrency worker pool for independent CPU-bound branches.
//  Structured task-group children avoid the overhead of nested detached tasks.
//

import Foundation

nonisolated enum ZipWorkerPool {

    /// Exact number of concurrent workers used by the pool.
    /// Caps fan-out to four logical processors without oversubscribing
    /// single-core environments.
    static var workerCount: Int {
        max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4))
    }

    /// Runs `operation` over `items` using at most `maxWorkers` concurrent tasks
    /// in a Swift Concurrency `TaskGroup`, guaranteeing execution off the main actor.
    static func map<Input: Sendable, Output: Sendable>(
        _ items: [Input],
        maxWorkers: Int = workerCount,
        operation: @escaping @Sendable (Input) async throws -> Output
    ) async throws -> [Output] {
        guard !items.isEmpty else { return [] }

        let limit = max(1, min(maxWorkers, items.count))

        return try await withThrowingTaskGroup(of: (Int, Output).self) { group in
            var results = [Output?](repeating: nil, count: items.count)
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < items.count, !Task.isCancelled else { return }
                let index = nextIndex
                let item = items[index]
                nextIndex += 1

                group.addTask(priority: .userInitiated) {
                    try Task.checkCancellation()
                    // Task-group children already execute independently of the
                    // caller's actor. A nested detached task only adds scheduling
                    // overhead and weakens structured cancellation.
                    let output = try await operation(item)
                    return (index, output)
                }
            }

            for _ in 0..<limit {
                enqueueNext()
            }

            while let (index, output) = try await group.next() {
                results[index] = output
                enqueueNext()
            }

            return results.compactMap { $0 }
        }
    }

    /// Races `items` across `maxWorkers` concurrent workers in a `TaskGroup`
    /// and cancels all remaining workers as soon as a non-nil result is found.
    static func raceFirstSuccess<Input: Sendable, Output: Sendable>(
        _ items: [Input],
        maxWorkers: Int = workerCount,
        operation: @escaping @Sendable (Input) -> Output?
    ) async -> Output? {
        guard !items.isEmpty else { return nil }

        let limit = max(1, min(maxWorkers, items.count))

        return await withTaskGroup(of: Output?.self) { group in
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < items.count, !Task.isCancelled else { return }
                let item = items[nextIndex]
                nextIndex += 1

                group.addTask(priority: .userInitiated) {
                    if Task.isCancelled { return nil }
                    // The child task is already scheduled independently.
                    // Avoid creating a second unstructured task per branch.
                    return operation(item)
                }
            }

            for _ in 0..<limit {
                enqueueNext()
            }

            while let result = await group.next() {
                if let found = result {
                    group.cancelAll()
                    return found
                }
                enqueueNext()
            }

            return nil
        }
    }
}

//
//  ZiplineActivityAttributes.swift
//  Shared between the Zipline app and the ZiplineWidgets extension.
//

import ActivityKit
import Foundation

/// Describes the "solve timer" Live Activity shown on the Lock Screen
/// and in the Dynamic Island.
nonisolated struct ZiplineActivityAttributes: ActivityAttributes {

    nonisolated struct ContentState: Codable, Hashable {

        nonisolated enum Status: String, Codable, Hashable {
            case running
            case paused
            case solved
        }

        /// A virtual start date, chosen so that `now - timerStart`
        /// equals the elapsed solve time. The system draws the ticking
        /// timer itself, so the app does not need to push updates.
        var timerStart: Date

        /// When set, the timer is frozen at this moment (paused or solved).
        var frozenAt: Date?

        var filledCells: Int
        var totalCells: Int
        var status: Status

        /// `ZipAccent.rawValue`
        var accent: String
    }

    var boardSize: Int
    var difficulty: String
}

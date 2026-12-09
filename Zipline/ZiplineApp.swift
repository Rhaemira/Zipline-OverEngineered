//
//  ZiplineApp.swift
//  Zipline
//

import SwiftUI
import UserNotifications

@main
struct ZiplineApp: App {

    @StateObject private var settings = ZipSettings()
    @State private var model = ZipGameModel()

    init() {
        UNUserNotificationCenter.current().delegate = ZipReminderScheduler.shared
    }

    var body: some Scene {
        WindowGroup {
            ZiplineHomeView(model: model)
                .environmentObject(settings)
                .zipThemed(settings)
        }
    }
}

//
//  ZipReminderScheduler.swift
//  Optional local daily reminders, delivered in the player's local time zone.
//

import Foundation
import UserNotifications

extension Notification.Name {
    static let ziplineOpenDailyChallenge = Notification.Name("zipline.openDailyChallenge")
}

@MainActor
final class ZipReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ZipReminderScheduler()
    private let requestIdentifier = "zipline.daily.challenge.reminder"
    nonisolated static let pendingOpenKey = "zipline.notifications.pendingDailyOpen"

    private override init() {
        super.init()
    }

    /// Returns false when permission is denied or scheduling fails.
    func configure(enabled: Bool, at time: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestIdentifier])

        guard enabled else { return true }

        let current = await center.notificationSettings()
        let authorized: Bool
        switch current.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            authorized = true
        case .notDetermined:
            authorized = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            authorized = false
        @unknown default:
            authorized = false
        }

        guard authorized else { return false }

        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        let content = UNMutableNotificationContent()
        content.title = "Your daily Zip is ready"
        content.body = "A fresh route is waiting. Keep your streak alive."
        content.sound = .default
        content.userInfo = ["ziplineRoute": "daily"]

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: requestIdentifier,
            content: content,
            trigger: trigger
        )

        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let shouldOpenDaily = response.notification.request.content.userInfo["ziplineRoute"] as? String == "daily"
        if shouldOpenDaily {
            UserDefaults.standard.set(true, forKey: Self.pendingOpenKey)
            Task { @MainActor in
                NotificationCenter.default.post(name: .ziplineOpenDailyChallenge, object: nil)
            }
        }
        completionHandler()
    }
}

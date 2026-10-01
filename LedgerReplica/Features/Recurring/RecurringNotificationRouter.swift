import Observation
import SwiftUI
import UserNotifications

@Observable
@MainActor
final class RecurringNotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RecurringNotificationRouter()
    var showsRules = false

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.content.userInfo["ruleID"] != nil {
            Task { @MainActor in Self.shared.showsRules = true }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

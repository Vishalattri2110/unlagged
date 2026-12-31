import Foundation
import UnlaggedCore
import UserNotifications

/// Notices appear only for the reminders switched on in Settings.
enum Reminders {
    private static let weekly = "weekly-check-up"

    static func askPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Mondays at 10:00. macOS delivers it even when Unlagged is closed.
    static func setWeekly(_ on: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [weekly])
        guard on else { return true }
        guard await askPermission() else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Time for a check-up"
        content.body = "Open Unlagged to see what can be cleared."
        let when = UNCalendarNotificationTrigger(
            dateMatching: DateComponents(hour: 10, weekday: 2), repeats: true)
        let request = UNNotificationRequest(identifier: weekly, content: content, trigger: when)
        return (try? await center.add(request)) != nil
    }

    static func send(_ alert: HelperAlert) async {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
    }

    static func warnLowSpace(free: String) async {
        let content = UNMutableNotificationContent()
        content.title = "Your disk is nearly full"
        content.body = "\(free) left. Open Unlagged to free some space."
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "low-space", content: content, trigger: nil))
    }
}

import Foundation
import UserNotifications

/// Timer und das tägliche Briefing als Mitteilung.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    static let briefingID = "daily-briefing"

    func allow() async throws {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        guard ok else { throw SpokenError("Dafür brauche ich Mitteilungen. Erlaube sie in den iPhone-Einstellungen unter Apps.") }
    }

    func timer(seconds: Int, label: String) async throws {
        try await allow()
        let c = UNMutableNotificationContent()
        c.title = "Timer abgelaufen"
        c.body = label
        c.sound = .default
        c.interruptionLevel = .active
        let t = UNTimeIntervalNotificationTrigger(timeInterval: Double(max(1, seconds)), repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: t))
    }

    func scheduleBriefing(enabled: Bool, minutes: Int, name: String) async throws {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.briefingID])
        guard enabled else { return }
        try await allow()
        let c = UNMutableNotificationContent()
        c.title = "Dein Briefing ist bereit"
        c.body = "Antippen, dann liest \(name) dir Wetter und Termine vor."
        c.sound = .default
        let at = DateComponents(hour: minutes / 60, minute: minutes % 60)
        try await center.add(UNNotificationRequest(identifier: Self.briefingID, content: c,
                                                   trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: true)))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if response.notification.request.identifier == Self.briefingID {
            Task { @MainActor in Launch.shared.request = .briefing }
        }
        done()
    }
}

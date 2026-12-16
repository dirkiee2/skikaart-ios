import UserNotifications

/// iOS verbergt lokale meldingen normaal terwijl de app open is.
final class FamilyNotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = FamilyNotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier.hasPrefix("skikaart-arrival-") ? [.banner, .sound] : []
    }
}

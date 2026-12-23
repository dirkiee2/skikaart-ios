import UserNotifications

/// iOS verbergt lokale meldingen normaal terwijl de app open is.
final class FamilyNotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = FamilyNotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        ["skikaart-arrival-", PauseReminder.prefix, RecordNotifier.prefix].contains { notification.request.identifier.hasPrefix($0) } ? [.banner, .sound] : []
    }
}

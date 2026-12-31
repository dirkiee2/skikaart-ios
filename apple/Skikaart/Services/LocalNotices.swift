import Foundation
import UserNotifications

/// Regelt meldingen buiten het scherm om. iOS laat deze aanroepen wachten op de meldingendienst.
/// Op de hoofdtaak stond de app daardoor bij het openen soms een minuut stil.
enum LocalNotices {
    /// Eén rij, zodat weghalen en toevoegen in de juiste volgorde gebeuren.
    private static let queue = DispatchQueue(label: "nl.skikaart.app.meldingen", qos: .userInitiated)

    static func add(id: String, title: String, body: String, after seconds: TimeInterval? = nil) {
        queue.async {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = seconds.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func remove(_ ids: [String], delivered: Bool = false) {
        queue.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: ids)
            if delivered { center.removeDeliveredNotifications(withIdentifiers: ids) }
        }
    }
}

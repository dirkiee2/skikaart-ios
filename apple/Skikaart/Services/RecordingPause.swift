import Foundation
import UserNotifications

/// Houdt bij hoelang een opname op pauze stond en of de skiër tijdens de pauze weer op pad gaat.
struct RecordingPause: Equatable {
    private(set) var since: Date?
    private(set) var total: TimeInterval = 0
    private var anchor: TrackPoint?
    private var alerted = false

    /// Zo ver van de pauzeplek, bovenop de onnauwkeurigheid van beide metingen, zit je niet meer aan de lunch.
    static let distance = 100.0

    mutating func begin(at now: Date, near point: TrackPoint?) {
        guard since == nil else { return }
        since = now
        alerted = false
        // Een oud punt kan ver van de pauzeplek liggen. Wacht dan op de eerste meting tijdens de pauze.
        anchor = point.flatMap { now.timeIntervalSince1970 - $0.t / 1000 < 120 ? $0 : nil }
    }

    mutating func end(at now: Date) {
        guard let since else { return }
        total += max(0, now.timeIntervalSince(since))
        self.since = nil
        anchor = nil
    }

    /// Verschoven begintijd, zodat een lopende teller de pauzes niet meetelt.
    func clockStart(from start: Date) -> Date { start.addingTimeInterval(total) }

    /// Eén keer waar per pauze, bij een betrouwbare meting ver genoeg van de pauzeplek.
    mutating func movedAway(_ point: TrackPoint) -> Bool {
        guard let since, !alerted, point.t / 1000 >= since.timeIntervalSince1970,
              let accuracy = point.acc, (0...100).contains(accuracy) else { return false }
        guard let anchor else {
            self.anchor = point
            return false
        }
        guard TrackAnalyzer.meters(anchor, point) > Self.distance + accuracy + (anchor.acc ?? 0) else { return false }
        alerted = true
        return true
    }
}

/// Herinnert aan een skidag die nog op pauze staat: na anderhalf uur, of zodra je weer op pad gaat.
@MainActor
final class PauseReminder {
    nonisolated static let prefix = "skikaart-pause-"
    private static let ids = [prefix + "time", prefix + "moved"]
    private var task: Task<Void, Never>?

    func begin(askPermission: Bool) {
        cancel()
        task = Task {
            if askPermission {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
            guard !Task.isCancelled else { return }
            LocalNotices.add(id: Self.ids[0], title: "Je skidag staat nog op pauze",
                     body: "Hervat de opname als je weer gaat skiën, of stop je skidag.", after: 90 * 60)
        }
    }

    func movedAway() {
        LocalNotices.remove([Self.ids[0]])
        LocalNotices.add(id: Self.ids[1], title: "Ga je weer skiën?",
                 body: "Je skidag staat op pauze. Hervat de opname om je afdalingen mee te tellen.")
    }

    func cancel() {
        task?.cancel()
        task = nil
        LocalNotices.remove(Self.ids, delivered: true)
    }
}

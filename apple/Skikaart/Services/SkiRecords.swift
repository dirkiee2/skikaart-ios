import Foundation
import UserNotifications

struct SkiRecord: Equatable, Identifiable {
    enum Kind: String, CaseIterable {
        case bestDay, longestRun, highestPoint

        var title: String {
            switch self {
            case .bestDay: "Meeste hoogtemeters"
            case .longestRun: "Langste afdaling"
            case .highestPoint: "Hoogste punt"
            }
        }

        var symbol: String {
            switch self {
            case .bestDay: "trophy.fill"
            case .longestRun: "point.topleft.down.to.point.bottomright.curvepath.fill"
            case .highestPoint: "mountain.2.fill"
            }
        }

        /// Zoveel meter verschil is nodig voor een melding, zodat ruis in de GPS geen record wordt.
        var margin: Double {
            switch self {
            case .bestDay, .longestRun: 50
            case .highestPoint: 25
            }
        }

        func value(_ day: TrackDaySummary) -> Double {
            switch self {
            case .bestDay: day.vertical
            case .longestRun: day.longestRunMeters
            case .highestPoint: day.maxAlt ?? 0
            }
        }
    }

    var id: String { kind.rawValue }
    let kind: Kind
    let value: Double
    let date: String

    var text: String {
        kind == .longestRun ? TrackAnalyzer.formatDistance(value) : PisteFormat.altitude(value)
    }
}

/// Persoonlijke records over alle skidagen op dit toestel. Dagen zonder afdaling, zoals een wandeling, tellen niet mee.
enum SkiRecords {
    /// Bij een gelijke stand houdt de oudste dag het record.
    static func all(_ days: some Collection<TrackDaySummary>) -> [SkiRecord] {
        let skiDays = days.filter { $0.runCount > 0 }.sorted { $0.date < $1.date }
        return SkiRecord.Kind.allCases.compactMap { kind in
            var best: SkiRecord?
            for day in skiDays where kind.value(day) > (best?.value ?? 0) {
                best = SkiRecord(kind: kind, value: kind.value(day), date: day.date)
            }
            return best
        }
    }

    /// Records van `date`. Een eerste skidag heeft niets om te verbreken.
    static func held(on date: String, days: some Collection<TrackDaySummary>) -> [SkiRecord] {
        guard days.contains(where: { $0.runCount > 0 && $0.date != date }) else { return [] }
        return all(days).filter { $0.date == date }
    }

    /// Records die `date` duidelijk heeft verbroken. Alleen deze geven een melding.
    static func broken(on date: String, days: some Collection<TrackDaySummary>) -> [SkiRecord] {
        let old = all(days.filter { $0.date != date })
        return held(on: date, days: days).filter { new in
            guard let before = old.first(where: { $0.kind == new.kind }) else { return false }
            return new.value >= before.value + new.kind.margin
        }
    }

    /// Wacht tot een afdaling voorbij is. Niemand hoeft tijdens het skiën op zijn telefoon te kijken.
    static func isSkiing(_ stats: DayStats) -> Bool {
        guard let run = stats.runs.last, let now = stats.endT else { return false }
        return now - run.endT < 60_000
    }
}

/// Meldt een verbroken record één keer per dag, ook als de app tussendoor opnieuw start.
@MainActor
final class RecordNotifier {
    nonisolated static let prefix = "skikaart-record-"
    private static let key = "skikaart.records.notified"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Geeft terug wat nog niet gemeld was en onthoudt dat.
    func claim(_ records: [SkiRecord]) -> [SkiRecord] {
        let known = Set(defaults.stringArray(forKey: Self.key) ?? [])
        let token = { (record: SkiRecord) in "\(record.date)|\(record.id)" }
        let fresh = records.filter { !known.contains(token($0)) }
        guard !fresh.isEmpty else { return [] }
        let today = known.filter { $0.hasPrefix(fresh[0].date) }
        defaults.set(Array(today) + fresh.map(token), forKey: Self.key)
        return fresh
    }

    func announce(_ records: [SkiRecord]) {
        let fresh = claim(records)
        guard let first = fresh.first else { return }
        let content = UNMutableNotificationContent()
        content.title = fresh.count == 1 ? "Nieuw persoonlijk record" : "\(fresh.count) nieuwe persoonlijke records"
        content.body = fresh.map { "\($0.kind.title)\($0.kind == .bestDay ? " op één dag" : ""): \($0.text)." }.joined(separator: " ")
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.prefix + first.date + "-" + first.id, content: content, trigger: nil))
    }
}

import Foundation

/// Geen spoor, groepscode, identificatie van groepsleden of GPS-coördinaten op de Watch.
struct WatchSkiDay: Codable, Equatable, Sendable {
    struct Meeting: Codable, Equatable, Sendable {
        let id: String?
        let name: String
        let time: String
        let coming: Bool
        let refreshed: Date
    }

    var sent: Date
    var started: Date?
    var lastFix: Date?
    var meters: Double
    var descents: Int
    var vertical: Int
    var sharing: Bool
    var meeting: Meeting?
    var message: String?

    func current(at now: Date) -> Bool {
        (-5...60).contains(now.timeIntervalSince(sent)) && Calendar.current.isDate(sent, inSameDayAs: now)
    }

    func visibleMeeting(at now: Date) -> Meeting? {
        guard let meeting, current(at: now), (-5...180).contains(now.timeIntervalSince(meeting.refreshed)) else { return nil }
        return meeting
    }
}

struct WatchRequest: Codable, Sendable {
    enum Action: Codable, Equatable, Sendable {
        case refresh
        case start(sharing: Bool)
        case stop(session: Date)
        case respond(meeting: String, coming: Bool)
    }
    let sent: Date
    let action: Action

    /// Een vertraagde opdracht mag nooit een nieuwere opname of afspraak wijzigen.
    func matches(_ day: WatchSkiDay, now: Date) -> Bool {
        guard (-5...20).contains(now.timeIntervalSince(sent)) else { return false }
        switch action {
        case .refresh: return true
        case let .start(sharing): return day.started == nil && day.sharing == sharing
        case let .stop(session): return day.started == session
        case let .respond(id, _): return day.visibleMeeting(at: now)?.id == id
        }
    }
}

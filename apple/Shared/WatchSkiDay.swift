import Foundation

public enum FamilyQuickKind: String, Codable, Sendable, CaseIterable {
    case lift, wait, lunch

    public var title: String {
        switch self {
        case .lift: "Boven aan de lift"
        case .wait: "Even wachten"
        case .lunch: "Tijd voor lunch"
        }
    }

    var symbol: String {
        switch self {
        case .lift: "mountain.2.fill"
        case .wait: "hand.raised.fill"
        case .lunch: "fork.knife"
        }
    }
}

/// De iPhone stuurt afgeleide afstanden en een windrichting, geen GPS-spoor of toegangscodes.
struct WatchSkiDay: Codable, Equatable, Sendable {
    struct Meeting: Codable, Equatable, Sendable {
        let id: String?
        let name: String
        let time: String
        let coming: Bool
        let refreshed: Date
    }

    struct Relative: Codable, Equatable, Sendable {
        let meters: Int
        let direction: String

        var distance: String {
            if meters < 25 { return "Binnen 25 m" }
            if meters < 1000 { return "\(meters) m" }
            return DutchDistance.text(Double(meters))
        }
    }

    struct Member: Codable, Equatable, Sendable {
        let name: String
        let measured: Date?
        let distance: Relative?

        func fresh(at now: Date) -> Bool {
            guard let measured else { return false }
            return (-5..<180).contains(now.timeIntervalSince(measured))
        }
    }

    struct Group: Codable, Equatable, Sendable {
        let session: UUID
        let refreshed: Date
        let members: [Member]
        let quick: FamilyQuickKind?
        let canSend: Bool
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
    var speedKmh: Int?
    var altitude: Int?
    var distanceToMeeting: Relative?
    var group: Group?
    /// Begintijd voor de teller, zonder pauzes. `started` herkent de opname.
    var clock: Date?
    var paused: Date?
    /// Of de Watch een training moet bijhouden zolang deze opname loopt.
    var workout: Bool?
    var topSpeedKmh: Int?
    var run: Run?
    var heights: Heights?

    func visibleGroup(at now: Date) -> Group? {
        guard let group, current(at: now), (-5..<180).contains(now.timeIntervalSince(group.refreshed)) else { return nil }
        return group
    }

    func recentFix(at now: Date) -> Bool {
        guard started != nil, paused == nil, let lastFix else { return false }
        return (-5...30).contains(now.timeIntervalSince(lastFix))
    }

    var contextOnly: Self {
        var copy = self
        copy.meeting = nil
        copy.group = nil
        copy.distanceToMeeting = nil
        return copy
    }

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
        case pause(session: Date)
        case resume(session: Date)
        case respond(meeting: String, coming: Bool)
        case quick(session: UUID, kind: FamilyQuickKind?)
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
        case let .pause(session): return day.started == session && day.paused == nil
        case let .resume(session): return day.started == session && day.paused != nil
        case let .quick(session, _):
            guard let group = day.visibleGroup(at: now) else { return false }
            return group.session == session && group.canSend
        case let .respond(id, _): return day.visibleMeeting(at: now)?.id == id
        }
    }
}

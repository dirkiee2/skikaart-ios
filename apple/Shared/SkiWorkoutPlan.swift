import Foundation

/// Bepaalt wat de training op de Watch moet doen als er een bericht van de iPhone komt.
/// De opname op de iPhone is leidend. Oude berichten starten of stoppen niets.
enum SkiWorkoutPlan {
    enum Step: Equatable, Sendable {
        case none, pause, resume, finish
        case start(session: Date)
        /// De iPhone heeft de Watch-app geopend voordat bekend was bij welke opname de training hoort.
        case bind(session: Date)
    }

    struct Running: Equatable, Sendable {
        var session: Date?
        let began: Date
        var paused = false
    }

    /// Vangnet voor een training die nooit een stopbericht krijgt.
    static let longest: TimeInterval = 14 * 3600
    private static let fresh: TimeInterval = 120

    static func next(day: WatchSkiDay?, running: Running?, skipped: Date?, now: Date) -> Step {
        guard let running else {
            guard let day, day.workout == true, let started = day.started, day.paused == nil,
                  !same(started, skipped), isFresh(day, now: now) else { return .none }
            return .start(session: started)
        }
        if now.timeIntervalSince(running.began) > longest { return .finish }
        guard let day else { return .none }
        guard let session = running.session else {
            if let started = day.started, day.workout == true, isFresh(day, now: now) { return .bind(session: started) }
            return day.started == nil && day.sent > running.began ? .finish : .none
        }
        // Het laatst bewaarde bericht kan van vóór deze training zijn.
        guard day.sent > running.began || same(day.started, session) else { return .none }
        guard day.workout == true, same(day.started, session) else { return .finish }
        if day.paused != nil { return running.paused ? .none : .pause }
        return running.paused ? .resume : .none
    }

    private static func isFresh(_ day: WatchSkiDay, now: Date) -> Bool {
        (-5...fresh).contains(now.timeIntervalSince(day.sent)) && Calendar.current.isDate(day.sent, inSameDayAs: now)
    }

    static func same(_ left: Date?, _ right: Date?) -> Bool {
        guard let left, let right else { return false }
        return abs(left.timeIntervalSince(right)) < 1
    }
}

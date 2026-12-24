import Foundation
import Testing
@testable import Skikaart

struct SkiWorkoutPlanTests {
    // Midden op de dag, zodat de tijden hieronder in elke tijdzone van Europa op dezelfde datum vallen.
    private let now = Date(timeIntervalSince1970: 1_798_632_000)
    private var started: Date { now.addingTimeInterval(-600) }

    private func day(sent: TimeInterval = 0, started: Date?, paused: Bool = false, workout: Bool? = true) -> WatchSkiDay {
        var day = WatchSkiDay(sent: now.addingTimeInterval(sent), started: started, lastFix: nil, meters: 0,
                              descents: 0, vertical: 0, sharing: false)
        day.paused = paused ? now : nil
        day.workout = workout
        return day
    }

    private func next(_ day: WatchSkiDay?, _ running: SkiWorkoutPlan.Running? = nil, skipped: Date? = nil) -> SkiWorkoutPlan.Step {
        SkiWorkoutPlan.next(day: day, running: running, skipped: skipped, now: now)
    }

    @Test func startsOnlyForAFreshRecordingWithTheSwitchOn() {
        #expect(next(day(started: started)) == .start(session: started))
        #expect(next(day(started: nil)) == .none)
        #expect(next(day(started: started, workout: false)) == .none)
        #expect(next(day(started: started, workout: nil)) == .none)
        #expect(next(day(started: started, paused: true)) == .none)
        #expect(next(day(sent: -600, started: started)) == .none)
        #expect(next(nil) == .none)
    }

    @Test func aWorkoutYouStoppedYourselfStaysOff() {
        #expect(next(day(started: started), skipped: started) == .none)
        #expect(next(day(started: started), skipped: started.addingTimeInterval(-3600)) == .start(session: started))
    }

    @Test func followsPauseResumeAndStop() {
        var running = SkiWorkoutPlan.Running(session: started, began: started)
        #expect(next(day(started: started), running) == .none)
        #expect(next(day(started: started, paused: true), running) == .pause)
        running.paused = true
        #expect(next(day(started: started, paused: true), running) == .none)
        #expect(next(day(started: started), running) == .resume)
        #expect(next(day(started: nil), running) == .finish)
        #expect(next(day(started: started, workout: false), running) == .finish)
        #expect(next(day(started: now), running) == .finish)
    }

    /// Bij het openen door de iPhone kan de Watch nog het bericht van een vorige dag hebben.
    @Test func anOldMessageDoesNotStopANewWorkout() {
        let running = SkiWorkoutPlan.Running(session: nil, began: now.addingTimeInterval(-3))
        #expect(next(day(sent: -4000, started: nil), running) == .none)
        #expect(next(day(sent: -5, started: started), running) == .bind(session: started))
        #expect(next(day(sent: -1, started: nil), running) == .finish)
        let bound = SkiWorkoutPlan.Running(session: started, began: now.addingTimeInterval(-3))
        #expect(next(day(sent: -4000, started: nil), bound) == .none)
        #expect(next(day(sent: -5, started: started), bound) == .none)
    }

    @Test func withoutThePhoneItKeepsGoingUntilTheLimit() {
        #expect(next(nil, .init(session: started, began: started)) == .none)
        #expect(next(nil, .init(session: started, began: now.addingTimeInterval(-15 * 3600))) == .finish)
    }

    @Test func theSwitchTravelsWithTheDayAndOlderMessagesStillWork() throws {
        let sent = day(started: started)
        let data = try JSONEncoder().encode(sent.contextOnly)
        #expect(try JSONDecoder().decode(WatchSkiDay.self, from: data).workout == true)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["workout"] = nil
        let older = try JSONDecoder().decode(WatchSkiDay.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(older.workout == nil)
        #expect(next(older) == .none)
    }
}

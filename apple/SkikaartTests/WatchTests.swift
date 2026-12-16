import Foundation
import Testing
@testable import Skikaart

struct WatchTests {
    private let now = Date(timeIntervalSince1970: 1_798_675_200)
    private var day: WatchSkiDay {
        WatchSkiDay(sent: now, started: now, lastFix: nil, meters: 2800, descents: 2, vertical: 800, sharing: false,
                    meeting: .init(id: "one", name: "Filzsteinalm", time: "12:30", coming: false, refreshed: now))
    }

    @Test func staleCommandsNeverChangeAnotherSessionOrMeeting() throws {
        let action = WatchRequest(sent: now, action: .stop(session: now))
        let encoded = try JSONEncoder().encode(action)
        let received = try JSONDecoder().decode(WatchRequest.self, from: encoded)
        #expect(received.matches(day, now: now))
        #expect(!received.matches(day, now: now.addingTimeInterval(21)))
        var updated = day
        updated.started = now.addingTimeInterval(1)
        #expect(!received.matches(updated, now: now))
        #expect(!WatchRequest(sent: now, action: .respond(meeting: "other", coming: true)).matches(day, now: now))
        #expect(WatchRequest(sent: now, action: .respond(meeting: "one", coming: true)).matches(day, now: now))
        updated.sent = now.addingTimeInterval(181)
        #expect(updated.visibleMeeting(at: updated.sent) == nil)
        #expect(!day.current(at: now.addingTimeInterval(65)))
    }

    @Test func startingRequiresMatchingSharingPreference() throws {
        var idle = day
        let request = WatchRequest(sent: now, action: .start(sharing: false))
        #expect(!request.matches(idle, now: now))
        idle.started = nil
        #expect(request.matches(idle, now: now))
        idle.sharing = true
        #expect(!request.matches(idle, now: now))
        let restored = try JSONDecoder().decode(WatchSkiDay.self, from: JSONEncoder().encode(idle))
        #expect(restored == idle)
    }
}

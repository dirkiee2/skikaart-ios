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

    @Test func pauseAndResumeOnlyMatchTheCurrentState() throws {
        let pause = WatchRequest(sent: now, action: .pause(session: now))
        let resume = WatchRequest(sent: now, action: .resume(session: now))
        #expect(pause.matches(day, now: now))
        #expect(!resume.matches(day, now: now))
        var paused = day
        paused.lastFix = now
        #expect(paused.recentFix(at: now))
        paused.paused = now
        paused.clock = now.addingTimeInterval(-60)
        #expect(!paused.recentFix(at: now))
        #expect(!pause.matches(paused, now: now))
        #expect(resume.matches(paused, now: now))
        #expect(!WatchRequest(sent: now, action: .resume(session: now.addingTimeInterval(1))).matches(paused, now: now))
        #expect(try JSONDecoder().decode(WatchSkiDay.self, from: JSONEncoder().encode(paused)) == paused)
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

extension WatchTests {
    @MainActor @Test func refreshHandlesBackgroundResponseAndDuplicateTaps() async throws {
        let link = WatchExchange()
        let response = try JSONEncoder().encode(day)
        var callbacks: WatchResponseHandlers?
        let task = link.send(.refresh) { _, handlers in callbacks = handlers }
        let handlers = try #require(callbacks)
        let second = link.send(.refresh) { _, _ in Issue.record("Dubbel verzoek") }
        #expect(second == nil)
        await Task.detached {
            handlers.reply(response)
            handlers.failure(URLError(.cancelled))
        }.value
        await task?.value
        #expect(!link.pending)
        #expect(link.connected)
        #expect(link.day == day)
        #expect(link.issue == nil)
    }

    @MainActor @Test func failedRefreshKeepsFiguresAndCanRetry() async throws {
        let link = WatchExchange()
        let response = try JSONEncoder().encode(day)
        link.readContext(response)
        let failure = link.send(.refresh) { _, handlers in
            Task.detached { handlers.failure(URLError(.notConnectedToInternet)) }
        }
        await failure?.value
        #expect(!link.connected)
        #expect(!link.pending)
        #expect(link.issue != nil)
        #expect(link.day?.meters == day.meters)
        let malformed = link.send(.refresh) { _, handlers in handlers.reply(Data()) }
        await malformed?.value
        #expect(!link.connected)
        let retry = link.send(.refresh) { _, handlers in
            Task.detached { handlers.reply(response) }
        }
        await retry?.value
        #expect(link.connected)
        #expect(link.issue == nil)
    }

    @MainActor @Test func lateRefreshNeverFinishesTheNextRequest() async throws {
        let link = WatchExchange()
        var old: WatchResponseHandlers?
        let timeout = link.send(.refresh, timeout: .milliseconds(5)) { _, handlers in old = handlers }
        await timeout?.value
        #expect(!link.pending)
        #expect(link.issue != nil)
        let late = try #require(old)
        let response = try JSONEncoder().encode(day)
        let next = link.send(.refresh) { _, handlers in
            late.reply(response)
            handlers.failure(URLError(.cancelled))
        }
        await next?.value
        #expect(!link.connected)
        #expect(link.day == nil)
    }
}

extension WatchTests {
    @Test func distanceAndCompassAreRelativeToTheSkier() throws {
        let start = FamilyProximity(lon: 12.1, lat: 47.2)
        let north = try #require(start.relative(lon: 12.1, lat: 47.201))
        #expect((110...112).contains(north.meters))
        #expect(north.direction == "N")
        #expect(start.relative(lon: 12.11, lat: 47.2)?.direction == "O")
        #expect(start.relative(lon: 12.09, lat: 47.19)?.direction == "ZW")
        #expect(start.relative(lon: 12.1, lat: 47.2)?.direction == "")
        #expect(start.relative(lon: .infinity, lat: 47.2) == nil)
    }

    @Test func olderLocationsNeverGiveALiveDistance() {
        let position = FamilyPosition(lon: 12, lat: 47, acc: 10, ts: now.timeIntervalSince1970 * 1000)
        #expect(FamilyProximity.fresh(position, at: now) != nil)
        #expect(FamilyProximity.fresh(position, at: now.addingTimeInterval(180)) == nil)
        var snapshot = day
        snapshot.lastFix = now
        #expect(snapshot.recentFix(at: now))
        #expect(!snapshot.recentFix(at: now.addingTimeInterval(31)))
    }

    @Test func quickMessagesCannotSwitchGroupAndFamilyDataStaysOutOfCache() throws {
        let key = UUID()
        var snapshot = day
        let target = WatchSkiDay.Relative(meters: 450, direction: "NO")
        snapshot.distanceToMeeting = target
        snapshot.group = .init(session: key, refreshed: now,
                               members: [.init(name: "Anna", measured: now, distance: target)],
                               quick: .lunch, canSend: true)
        let request = WatchRequest(sent: now, action: .quick(session: key, kind: .wait))
        let encoded = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(WatchRequest.self, from: encoded)
        #expect(decoded.matches(snapshot, now: now))
        #expect(!WatchRequest(sent: now, action: .quick(session: UUID(), kind: nil)).matches(snapshot, now: now))
        let text = String(decoding: try JSONEncoder().encode(snapshot.contextOnly), as: UTF8.self)
        #expect(!text.contains("Anna"))
        #expect(!text.contains("Filzsteinalm"))
        #expect(!text.contains("distanceToMeeting"))
        #expect(snapshot.contextOnly.group == nil)
    }
}

extension WatchTests {
    @MainActor @Test func backgroundUpdateDoesNotReviveOldFamilyPositions() async throws {
        let link = WatchExchange()
        var snapshot = day
        snapshot.sent = Date().addingTimeInterval(-70)
        snapshot.meeting = .init(id: "one", name: "Filzsteinalm", time: "12:30", coming: false, refreshed: snapshot.sent)
        snapshot.distanceToMeeting = .init(meters: 125, direction: "N")
        let data = try JSONEncoder().encode(snapshot)
        let request = link.send(.refresh) { _, handlers in handlers.reply(data) }
        await request?.value
        #expect(link.day?.distanceToMeeting != nil)
        snapshot.sent = Date()
        link.readContext(try JSONEncoder().encode(snapshot.contextOnly))
        #expect(link.day?.distanceToMeeting == nil)
        #expect(link.day?.meeting == nil)
        #expect(link.day?.meters == snapshot.meters)
    }
}

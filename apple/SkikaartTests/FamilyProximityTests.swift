import Foundation
import Testing
@testable import Skikaart

struct FamilyProximityTests {
    private let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)

    private func group(id: String = "today", time: String = "12:30", coming: [String] = ["me", "anna"],
                       age: Double = 10, accuracy: Double? = 10, latitude: Double = 47.201) -> FamilyState {
        let ts = noon.timeIntervalSince1970 * 1000
        let meeting = FamilyMeet(meetingId: id, coming: coming, name: "Filzsteinalm", lon: 12.1, lat: 47.2,
                                 time: time, area: nil, by: "me", ts: ts - 120_000)
        let position = FamilyPosition(lon: 12.1, lat: latitude, acc: accuracy, ts: ts - age * 1000)
        let members = ["me", "anna", "bob"].map {
            FamilyMember(id: $0, name: $0, color: "#000000", pos: position, hasPush: nil)
        }
        return FamilyState(group: .init(code: "test", name: "test"), you: "me", members: members,
                           meet: meeting, plan: [])
    }

    @Test func arrivalMatchesTheRouteAndTheMeetingDay() throws {
        let meeting = try #require(group().meet)
        let date = try #require(Calendar.current.date(bySettingHour: 12, minute: 5, second: 50, of: noon))
        let arrival = try #require(meeting.arrival(at: date, minutes: 20))
        #expect(Calendar.current.component(.minute, from: arrival.time) == 25)
        #expect(arrival.margin == 5)
        #expect(meeting.arrival(at: date, minutes: 28)?.margin == -3)
        #expect(meeting.arrival(at: date.addingTimeInterval(86400), minutes: 28) == nil)
        #expect(group(time: "26:61").meet?.scheduled() == nil)
    }

    @Test func optInIsScopedAndDoesNotNotifyTwice() {
        var alerts = FamilyArrivalAlerts()
        #expect(alerts.arrivals(in: group(), now: noon).isEmpty)
        alerts.listen(to: "today")
        #expect(alerts.arrivals(in: group(), now: noon) == ["anna"])
        #expect(alerts.arrivals(in: group(), now: noon).isEmpty)
        #expect(alerts.arrivals(in: group(coming: ["me", "anna", "bob"]), now: noon) == ["bob"])
        #expect(alerts.arrivals(in: group(id: "changed"), now: noon).isEmpty)
        #expect(alerts.meetingID == nil)
    }

    @Test func skipOldInaccurateDistantAndUnconfirmedPositions() {
        var alerts = FamilyArrivalAlerts()
        alerts.listen(to: "today")
        for state in [group(age: 180), group(age: 130), group(accuracy: nil), group(accuracy: 51),
                      group(latitude: 47.202), group(age: -8), group(coming: [])] {
            #expect(alerts.arrivals(in: state, now: noon).isEmpty)
        }
        #expect(alerts.arrivals(in: group(), now: noon) == ["anna"])
    }

    @Test func expiredMeetingDisarmsAlerts() throws {
        var alerts = FamilyArrivalAlerts()
        alerts.listen(to: "today")
        let past = try #require(Calendar.current.date(bySettingHour: 13, minute: 1, second: 0, of: noon))
        #expect(alerts.arrivals(in: group(), now: past).isEmpty)
        #expect(alerts.meetingID == nil)
    }
}

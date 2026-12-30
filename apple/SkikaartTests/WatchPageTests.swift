import Foundation
import Testing
@testable import Skikaart

@Suite("Schermen op de Watch")
struct WatchPageTests {
    private let now = Date(timeIntervalSince1970: 1_798_675_200)

    private func day(started: Bool = true) -> WatchSkiDay {
        WatchSkiDay(sent: now, started: started ? now.addingTimeInterval(-3600) : nil, lastFix: now,
                    meters: 8640, descents: 5, vertical: 1460, sharing: false)
    }

    private func point(_ secondsAgo: Double, _ altitude: Double?) -> TrackPoint {
        TrackPoint(t: (now.timeIntervalSince1970 - secondsAgo) * 1000, lon: 12, lat: 47, alt: altitude, speed: nil, acc: 5)
    }

    @Test func showsOnlyPagesWithFigures() {
        #expect(WatchPage.visible(day(started: false), now: now) == [.today])
        #expect(WatchPage.visible(day(), now: now) == [.run, .today])
        var full = day()
        full.workout = true
        full.heights = .init(end: now, values: [1800, 1790])
        full.group = .init(session: UUID(), refreshed: now, members: [], quick: nil, canSend: true)
        #expect(WatchPage.visible(full, now: now) == WatchPage.allCases)
        // Oude familiegegevens verdwijnen, de cijfers van de opname blijven staan.
        #expect(WatchPage.visible(full, now: now.addingTimeInterval(200)) == [.run, .today, .heights, .heart])
        full.started = nil
        #expect(WatchPage.visible(full, now: now) == [.today, .family])
    }

    @Test func meetingAloneShowsTheFamilyPage() {
        var idle = day(started: false)
        idle.meeting = .init(id: "one", name: "Filzsteinalm", time: "12:30", coming: false, refreshed: now)
        #expect(WatchPage.visible(idle, now: now) == [.today, .family])
    }

    @Test func messageFromAnOlderPhoneStaysReadable() throws {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(day())) as? [String: Any])
        for key in ["run", "heights", "topSpeedKmh"] { fields[key] = nil }
        let older = try JSONDecoder().decode(WatchSkiDay.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(older.run == nil && older.heights == nil && older.topSpeedKmh == nil)
        #expect(older.meters == 8640)
    }

    @Test func newFiguresSurviveTheTripAndHoldNoFamilyData() throws {
        var full = day()
        full.topSpeedKmh = 68
        full.run = .init(number: 6, meters: 2100, vertical: 412, topSpeedKmh: 58, skiing: true)
        full.heights = .init(end: now, values: [1800, nil, 1790])
        let received = try JSONDecoder().decode(WatchSkiDay.self, from: JSONEncoder().encode(full.contextOnly))
        #expect(received == full)
    }

    @Test func heightsAverageTheLastHalfHourOnly() throws {
        let points = [point(1900, 3000), point(1000, 2000), point(995, 2010), point(500, nil), point(10, 1500), point(5, 1510)]
        let heights = try #require(WatchFigures.heights(points, now: now))
        #expect(heights.values.count == WatchSkiDay.Heights.slots)
        #expect(heights.values.compactMap { $0 } == [2005, 1505])
        #expect(heights.latest == 1505)
        #expect(WatchFigures.heights([point(10, 1500)], now: now) == nil)
        #expect(WatchFigures.heights([], now: now) == nil)
        #expect(WatchFigures.heights([point(100, .nan), point(10, 12_000)], now: now) == nil)
    }

    @Test func aLongGapBreaksTheHeightLine() throws {
        var values = [Int?](repeating: nil, count: WatchSkiDay.Heights.slots)
        (values[0], values[5], values[20], values[44]) = (1000, 1010, 1100, 1200)
        let line = WatchSkiDay.Heights(end: now, values: values).line
        #expect(line.map(\.altitude) == [1000, 1010, 1100, 1200])
        #expect(line.map(\.piece) == [0, 0, 1, 2])
        #expect(line.last?.date == now.addingTimeInterval(-20))
        #expect(line.first?.date == now.addingTimeInterval(-1780))
    }

    @Test func runShowsTheLatestDescent() throws {
        #expect(WatchFigures.run(TrackAnalyzer.analyzeDay([]), skiing: false) == nil)
        // Lift omhoog en daarna een afdaling van 300 meter met 10 m/s.
        let start = now.timeIntervalSince1970 - 900
        let points = (0...600).map { second -> TrackPoint in
            let up = Double(min(second, 300)), down = Double(max(0, second - 300))
            return TrackPoint(t: (start + Double(second)) * 1000, lon: 12, lat: 47 + (up * 4 - down * 10) / 111_320,
                              alt: 1500 + up - down, speed: second > 300 ? 10 : 4, acc: 5)
        }
        let stats = TrackAnalyzer.analyzeDay(points)
        let run = try #require(WatchFigures.run(stats, skiing: true))
        let last = try #require(stats.runs.last)
        #expect(run.number == stats.runs.count)
        #expect(run.meters == last.meters)
        #expect((250...310).contains(run.vertical))
        #expect(run.topSpeedKmh == 36)
        #expect(run.skiing)
    }
}

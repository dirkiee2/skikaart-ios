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
        full.run?.start = now.addingTimeInterval(-252)
        full.run?.end = now
        full.run?.piste = .init(title: "Piste 26", difficulty: "rood", colorHex: "#d32f2f")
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
        #expect(run.start == Date(timeIntervalSince1970: last.startT / 1000))
        #expect(run.averageKmh == Int((last.meters / ((last.endT - last.startT) / 1000) * 3.6).rounded()))

        // De naam komt er pas na de afdaling bij, en alleen als de herkenning zeker genoeg is.
        #expect(WatchFigures.run(stats, skiing: true, matches: [last.id: match(last.id)])?.piste == nil)
        #expect(WatchFigures.run(stats, skiing: false, matches: [last.id: match(last.id)])?.piste
            == .init(title: "Piste 26", difficulty: "rood", colorHex: "#d32f2f"))
        #expect(WatchFigures.run(stats, skiing: false, matches: [last.id: match(last.id, confidence: 0.44)])?.piste == nil)
        #expect(WatchFigures.run(stats, skiing: false, matches: ["run-0-1": match("run-0-1")])?.piste == nil)
        #expect(WatchFigures.piste(match(last.id, name: "Skiroute", ref: "")) == nil)
        #expect(WatchFigures.piste(match(last.id, difficulty: "Onbekend"))?.difficulty == nil)
        #expect(WatchFigures.piste(match(last.id, kind: "lift")) == nil)
    }

    private func match(_ id: String, kind: String = "run", name: String = "26", ref: String = "26",
                       difficulty: String = "Rood", confidence: Double = 0.45) -> TrackSegmentMatch {
        TrackSegmentMatch(segmentId: id, kind: kind, key: "k", name: name, ref: ref, colorHex: "#d32f2f", shape: "disc",
                          difficultyLabel: difficulty, liftType: nil, typeLabel: nil, confidence: confidence,
                          midpoint: [12, 47], bounds: nil)
    }

    @Test func pisteTitlesFollowTheMapData() {
        #expect(PisteFormat.matched(name: "54", ref: "54") == "Piste 54")
        #expect(PisteFormat.matched(name: "Piste 31a", ref: "31a") == "Piste 31a")
        #expect(PisteFormat.matched(name: "Pardatschgrat", ref: "14") == "Piste 14")
        #expect(PisteFormat.matched(name: "Höhenweg", ref: "Höhenweg") == "Höhenweg")
        #expect(PisteFormat.matched(name: "10 Talabfahrt", ref: "10 Talabfahrt") == "10 Talabfahrt")
        #expect(PisteFormat.matched(name: "Piste", ref: "") == nil)
    }

    @Test func runEndsWhenTheSkierStandsStill() throws {
        let start = now.timeIntervalSince1970 - 300
        let points = (0...300).map { second in
            TrackPoint(t: (start + Double(second)) * 1000, lon: 12, lat: 47 - Double(second) * 10 / 111_320,
                       alt: 1800 - Double(second), speed: 10, acc: 5)
        }
        let stats = TrackAnalyzer.analyzeDay(points)
        #expect(stats.runs.count == 1)
        #expect(WatchFigures.skiing(stats, now: now.addingTimeInterval(60)))
        #expect(!WatchFigures.skiing(stats, now: now.addingTimeInterval(90)))
        #expect(!WatchFigures.skiing(TrackAnalyzer.analyzeDay([]), now: now))
    }

    private func finished(_ end: Date, skiing: Bool = false, piste: String? = nil) -> WatchSkiDay {
        var result = day()
        result.run = .init(number: 5, meters: 2100, vertical: 412, topSpeedKmh: 58, skiing: skiing,
                           start: end.addingTimeInterval(-252), end: end,
                           piste: piste.map { .init(title: $0, difficulty: nil, colorHex: nil) })
        return result
    }

    @Test func buzzesOncePerRun() {
        var signal = RunSignal()
        #expect(!signal.rings(finished(now, skiing: true), now: now))
        #expect(signal.rings(finished(now), now: now.addingTimeInterval(60)))
        // De naam of een iets later einde is geen nieuwe afdaling.
        #expect(!signal.rings(finished(now, piste: "Piste 26"), now: now.addingTimeInterval(65)))
        #expect(!signal.rings(finished(now.addingTimeInterval(20)), now: now.addingTimeInterval(90)))
        // Doorgeskied na een stop, en daarna de volgende afdaling.
        let later = now.addingTimeInterval(180)
        #expect(!signal.rings(finished(later, skiing: true), now: later))
        #expect(signal.rings(finished(later), now: later.addingTimeInterval(60)))
        let old = now.addingTimeInterval(1200)
        #expect(!signal.rings(finished(old), now: old.addingTimeInterval(301)))
        #expect(!signal.rings(finished(old), now: old.addingTimeInterval(310)))
    }

    @Test func openingTheAppOrAnOlderPhoneDoesNotBuzz() {
        var signal = RunSignal()
        #expect(!signal.rings(finished(now), now: now.addingTimeInterval(60)))
        #expect(!signal.rings(finished(now), now: now.addingTimeInterval(70)))
        var older = day()
        older.run = .init(number: 6, meters: 2100, vertical: 412, topSpeedKmh: 58, skiing: false)
        #expect(!signal.rings(older, now: now))
        #expect(older.run?.averageKmh == nil)
        var stopped = finished(now.addingTimeInterval(600))
        stopped.started = nil
        #expect(!signal.rings(stopped, now: now.addingTimeInterval(660)))
    }

    @Test func heartRateCountsOnlyDuringTheRun() {
        var log = PulseLog()
        #expect(log.average(from: now, to: now.addingTimeInterval(60)) == nil)
        for (seconds, bpm) in [(0.0, 90), (10, 120), (20, 130), (20, 200), (30, 134), (80, 80)] {
            log.add(bpm, at: now.addingTimeInterval(seconds))
        }
        #expect(log.average(from: now.addingTimeInterval(5), to: now.addingTimeInterval(60)) == 128)
        #expect(log.average(from: now.addingTimeInterval(15), to: now.addingTimeInterval(60)) == nil)
        log.add(100, at: now.addingTimeInterval(9000))
        #expect(log.average(from: now, to: now.addingTimeInterval(60)) == nil)
    }
}

import UIKit
import Foundation
import Testing
@testable import Skikaart

@Suite("TrackStats en opslag-compatibiliteit")
struct TrackStatsTests {
    /// Lijn van (lon0,lat0,h0) naar (lon1,lat1,h1) in `secs` seconden, een punt per 5 s.
    private func leg(
        t0: Double,
        from: (Double, Double, Double),
        to: (Double, Double, Double),
        secs: Double
    ) -> [TrackPoint] {
        var out: [TrackPoint] = []
        let n = Int((secs / 5.0).rounded())
        for i in 0...n {
            let f = Double(i) / Double(n)
            out.append(TrackPoint(
                t: t0 + Double(i) * 5000.0,
                lon: from.0 + (to.0 - from.0) * f,
                lat: from.1 + (to.1 - from.1) * f,
                alt: from.2 + (to.2 - from.2) * f,
                speed: nil,
                acc: 5
            ))
        }
        return out
    }

    private func sampleDay() -> [TrackPoint] {
        var day: [TrackPoint] = []
        var t = 1_770_714_000_000.0 // 2026-02-10 09:00 UTC
        let bottom = (10.3, 46.96, 1800.0)
        let top = (10.3, 46.975, 2200.0)
        for _ in 0..<2 {
            day.append(contentsOf: leg(t0: t, from: bottom, to: top, secs: 360))
            t += 365_000
            day.append(contentsOf: leg(t0: t, from: top, to: top, secs: 120))
            t += 125_000
            day.append(contentsOf: leg(t0: t, from: top, to: (10.31, 46.967, 2000.0), secs: 120))
            t += 125_000
            day.append(contentsOf: leg(t0: t, from: (10.31, 46.967, 2000.0), to: bottom, secs: 120))
            t += 125_000
            day.append(contentsOf: leg(t0: t, from: bottom, to: bottom, secs: 90))
            t += 95_000
        }
        return day
    }

    @Test("Telt afdalingen en liftritten")
    func countsRunsAndLifts() {
        let stats = TrackAnalyzer.analyzeDay(sampleDay())
        #expect(stats.runs.count == 2)
        #expect(stats.lifts.count == 2)
    }

    @Test("Rekent kilometers, hoogtemeters en topsnelheid")
    func computesMetrics() {
        let stats = TrackAnalyzer.analyzeDay(sampleDay())
        #expect(stats.skiMeters > 4000)
        #expect(stats.skiMeters < 5000)
        #expect(stats.vertical > 650)
        #expect(stats.vertical < 820)
        #expect(stats.topSpeed > 6)
        #expect(stats.topSpeed < 12)
        #expect(abs((stats.maxAlt ?? 0) - 2200.0) < 1.0)
    }

    @Test("Negeert een GPS-sprong en onnauwkeurige punten")
    func ignoresGpsJumpAndLowAccuracy() {
        var noisy = sampleDay()
        noisy.insert(TrackPoint(t: noisy[29].t + 1000, lon: 11.5, lat: 47.5, alt: 2000, speed: nil, acc: 5), at: 30)
        noisy.insert(TrackPoint(t: noisy[39].t + 1000, lon: 10.4, lat: 46.9, alt: 1000, speed: nil, acc: 300), at: 40)
        let stats = TrackAnalyzer.analyzeDay(noisy)
        #expect(stats.runs.count == 2)
        #expect(stats.topSpeed < 12)
    }

    @Test("Geeft lege statistieken bij te weinig punten")
    func emptyStatsWhenTooFewPoints() {
        #expect(TrackAnalyzer.analyzeDay([]).runs.isEmpty)
    }

    @Test("Meet afstand, snelheid en duur ook bij een vlak testrondje met de auto")
    func flatDriveComputesDistanceSpeedAndDuration() {
        // 30 punten over 150 s op vlakke weg (±16 m/s ≈ 58 km/u, 0 m hoogteverschil).
        let t0 = 1_770_714_000_000.0
        let flat = leg(t0: t0, from: (5.10, 52.08, 4.0), to: (5.135, 52.08, 4.0), secs: 150)
        let stats = TrackAnalyzer.analyzeDay(flat)
        #expect(stats.runs.isEmpty)
        #expect(stats.lifts.isEmpty)
        #expect(stats.totalMeters > 2200)
        #expect(stats.totalMeters < 2600)
        #expect(stats.effectiveMeters == stats.totalMeters)
        #expect(stats.overallTopSpeed > 14)
        #expect(stats.overallTopSpeed < 19)
        #expect(stats.effectiveTopSpeed == stats.overallTopSpeed)
        #expect(stats.avgMovingSpeed > 14)
        #expect(stats.movingSeconds >= 140)
        #expect(stats.effectiveDurationSeconds >= 140)
    }

    @Test("Behoudt GPS-punten zonder hoogte en splitst losse sessies in MultiLineString")
    func keepsPointsWithoutAltitudeAndSplitsSessionGaps() {
        let t0 = 1_770_714_000_000.0
        let morning = (0...6).map { i in
            TrackPoint(t: t0 + Double(i) * 5_000, lon: 5.10 + Double(i) * 0.001, lat: 52.08, alt: nil, speed: 12.0, acc: 8)
        }
        // 15 minuten later een nieuwe sessie 2 km verderop: sprong mag niet bij totalMeters komen.
        let afternoonStart = t0 + 900_000
        let afternoon = (0...6).map { i in
            TrackPoint(t: afternoonStart + Double(i) * 5_000, lon: 5.13 + Double(i) * 0.001, lat: 52.08, alt: nil, speed: 15.0, acc: 8)
        }
        let stats = TrackAnalyzer.analyzeDay(morning + afternoon)
        #expect(stats.points.count == 14)
        #expect(stats.maxAlt == nil)
        #expect(stats.totalMeters > 700)
        #expect(stats.totalMeters < 1100)
        #expect(stats.overallTopSpeed == 15.0)
        #expect(stats.currentSpeed == 15.0)

        let geo = TrackAnalyzer.geoJSON(for: stats.points)
        #expect(geo.contains("MultiLineString"))
    }

    @Test("TrackPoint en DayFile zijn compatibel met het React Native JSON-formaat")
    func reactNativeJsonCompatibility() throws {
        let raw = #"{"date":"2026-02-10","areaId":"7c2f2690d339","points":[[1770714000000,10.3,46.96,1800,null,5],[1770714005000,10.301,46.961,1795,8.5,4]]}"#
        let decoded = try JSONDecoder().decode(DayFile.self, from: Data(raw.utf8))
        #expect(decoded.date == "2026-02-10")
        #expect(decoded.areaId == "7c2f2690d339")
        #expect(decoded.points.count == 2)
        #expect(decoded.points[0].speed == nil)
        #expect(decoded.points[1].speed == 8.5)

        let reencoded = try JSONEncoder().encode(decoded)
        let again = try JSONDecoder().decode(DayFile.self, from: reencoded)
        #expect(again == decoded)
    }

    @Test("RoutePrefs en OfflineRecord lezen React Native JSON zonder verlies")
    func prefsAndOfflineCompatibility() throws {
        let prefJson = #"{"max":"easy-strict"}"#
        let pref = try JSONDecoder().decode(RoutePrefs.self, from: Data(prefJson.utf8))
        #expect(pref.max == .easyStrict)

        let offlineJson = #"{"areaId":"5372192bd888","name":"Zillertal Arena","packId":"p1","savedAt":1770714000000,"bytes":12582912,"complete":true,"placesOk":false,"demTotal":4,"demFailed":1}"#
        let rec = try JSONDecoder().decode(OfflineRecord.self, from: Data(offlineJson.utf8))
        #expect(rec.isPartial)
        #expect(!rec.isFull)
        #expect(rec.issues.count == 2)
    }

    @Test("Run3DPresentation.embedURL codeert identiek aan JavaScript encodeURIComponent")
    func embed3dUrlEncoding() {
        let fly = Run3DPresentation(areaId: "7c2f2690d339", group: "ref:1&a=b/c", title: "Piste 1", fly: true)
        #expect(
            fly.embedURL.absoluteString
                == "https://ski-app.skikaart.workers.dev/#embed3d=7c2f2690d339%7Cref%3A1%26a%3Db%2Fc&vlieg=1"
        )

        let view3d = Run3DPresentation(areaId: "7c2f2690d339", group: "1", title: "Piste 1", fly: false)
        #expect(
            view3d.embedURL.absoluteString
                == "https://ski-app.skikaart.workers.dev/#embed3d=7c2f2690d339%7C1"
        )
    }
}

@Suite("Opname starten en herstellen")
@MainActor
struct RecordingLifecycleTests {
    @Test func rejectsInvalidAndOutdatedSamples() {
        let start = Date(timeIntervalSince1970: 1000)
        func point(_ seconds: Double, error: Double? = 5, latitude: Double = 47) -> TrackPoint {
            TrackPoint(t: seconds * 1000, lon: 12, lat: latitude, alt: nil, speed: nil, acc: error)
        }
        let samples = [point(900), point(1001, error: nil), point(1002, error: 110), point(1003),
                       point(1003), point(1004, latitude: 49), point(1005), point(1250)]
        let result = TrackRecorder.acceptedSamples(samples, since: start, after: nil, now: start.addingTimeInterval(10))
        #expect(result.map(\.t) == [1003000, 1005000])
    }

    @Test func recoveryRequiresExplicitActionAndExpires() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let current = TrackingStateFile(areaId: "bbbfaa27816f", startedAt: Date().timeIntervalSince1970 * 1000)
        try await files.writeJSON(current, to: "tracking.json")
        let recorder = TrackRecorder(files: files)
        await recorder.loadInitialState()
        #expect(recorder.interruptedSession == current)
        #expect(!recorder.isRecording)
        let old = TrackingStateFile(areaId: current.areaId, startedAt: current.startedAt - 172800000)
        try await files.writeJSON(old, to: "tracking.json")
        let next = TrackRecorder(files: files)
        await next.loadInitialState()
        #expect(next.interruptedSession == nil)
        #expect(await files.exists("tracking.json") == false)
    }
}

extension TrackStatsTests {
    @MainActor
    @Test("Deelkaart gebruikt alleen ski-afstand en rendert op 1080 × 1350")
    func shareImage() throws {
        let stats = TrackAnalyzer.analyzeDay(sampleDay())
        let card = DayPostcard(date: "Dinsdag 10 februari", stats: stats)
        #expect(card.distance == TrackAnalyzer.formatDistance(stats.skiMeters).replacingOccurrences(of: ".", with: ","))
        #expect(card.count == "2")
        #expect(!card.description.contains("46.96"))
        let image = try #require(PostcardArt(card: card).render())
        #expect(image.cgImage?.width == 1080)
        #expect(image.cgImage?.height == 1350)
        #if targetEnvironment(simulator)
        let png = try #require(image.pngData())
        Attachment.record(png, named: "skikaart-voorbeeld.png")
        #endif
    }

    @Test("Wandeling wordt niet als ski-afstand gedeeld")
    func walkSummary() {
        let points = leg(t0: 1_770_714_000_000, from: (10,47,800), to: (10,47.002,800), secs: 180)
        let card = DayPostcard(date: "Vrijdag", stats: TrackAnalyzer.analyzeDay(points))
        #expect(card.distanceLabel == "afgelegd")
        #expect(card.durationLabel == "Duur")
        #expect(!card.hasRuns)
    }
}

extension TrackStatsTests {
    @Test func dateHasOneCapital() {
        #expect(SkiDayDateFormatter.longDate("2018-03-14") == "Woensdag 14 maart 2018")
        #expect(SkiDayDateFormatter.longDate("geen datum") == "geen datum")
    }

    @MainActor @Test func summariesAreReusedUntilTheDayFileChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let date = "2018-03-14"
        let path = "days/\(date).json"
        try await files.writeJSON([date], to: "days-index.json")
        try await files.writeJSON(DayFile(date: date, areaId: nil, locationName: "Eerst", source: nil, points: sampleDay()), to: path)
        // Hele seconden: het bestandssysteem bewaart een teruggezette datum minder precies.
        let stamp = Date(timeIntervalSince1970: 1_770_000_000)
        let full = root.appendingPathComponent(path).path
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: full)
        let recorder = TrackRecorder(files: files)
        await recorder.loadInitialState()
        await recorder.refreshDaySummaries()
        #expect(recorder.daySummaries[date]?.locationName == "Eerst")

        // Zelfde wijzigingsdatum: het bestand wordt niet opnieuw gelezen.
        try await files.writeJSON(DayFile(date: date, areaId: nil, locationName: "Later", source: nil, points: sampleDay()), to: path)
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: full)
        await recorder.refreshDaySummaries()
        #expect(recorder.daySummaries[date]?.locationName == "Eerst")
        try FileManager.default.setAttributes([.modificationDate: stamp.addingTimeInterval(60)], ofItemAtPath: full)
        await recorder.refreshDaySummaries()
        #expect(recorder.daySummaries[date]?.locationName == "Later")
    }
}

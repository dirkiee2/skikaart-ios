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

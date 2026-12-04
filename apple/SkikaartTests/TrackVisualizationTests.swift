import Foundation
import Testing
@testable import Skikaart

@Suite("Skidag-visualisatie, snelheidsverloop en tijdlijn-replay")
struct TrackVisualizationTests {
    private func sampleSkiDay() -> (points: [TrackPoint], stats: DayStats) {
        var pts: [TrackPoint] = []
        var t = 1_770_715_500_000.0 // 2026-02-10 09:25 UTC

        // 1. Lift omhoog (1800 -> 2200 m in 360 s)
        for i in 0...72 {
            let f = Double(i) / 72.0
            pts.append(TrackPoint(
                t: t,
                lon: 11.943 + 0.008 * f,
                lat: 47.244 + 0.014 * f,
                alt: 1800.0 + 400.0 * f,
                speed: 4.5,
                acc: 4.0
            ))
            t += 5_000
        }

        // 2. Korte pauze bovenop (30 s)
        for _ in 0..<6 {
            pts.append(TrackPoint(t: t, lon: 11.951, lat: 47.258, alt: 2200.0, speed: 0.0, acc: 4.0))
            t += 5_000
        }

        // 3. Eerste afdaling: langzaam startend -> snel middenstuk -> rustig uitglijden (2200 -> 1800 m in 240 s)
        for i in 0...48 {
            let f = Double(i) / 48.0
            let speedMs = 3.0 + 11.0 * sin(f * .pi) // 11 km/u -> 50 km/u -> 11 km/u
            pts.append(TrackPoint(
                t: t,
                lon: 11.951 + 0.006 * sin(f * .pi) - 0.008 * f,
                lat: 47.258 - 0.014 * f,
                alt: 2200.0 - 400.0 * f,
                speed: speedMs,
                acc: 4.0
            ))
            t += 5_000
        }

        // 4. Lange lunchpauze (1 uur = 3600 s)
        t += 3_600_000

        // 5. Tweede afdaling (1800 -> 1500 m in 180 s)
        for i in 0...36 {
            let f = Double(i) / 36.0
            pts.append(TrackPoint(
                t: t,
                lon: 11.943 - 0.008 * f,
                lat: 47.244 - 0.010 * f,
                alt: 1800.0 - 300.0 * f,
                speed: 9.0,
                acc: 4.0
            ))
            t += 5_000
        }

        let stats = TrackAnalyzer.analyzeDay(pts)
        return (stats.points, stats)
    }

    @Test("Snelheidsgradatie verloopt van groen naar rood en rondt bovengrens netjes af")
    func speedGradientColorsAndScale() {
        let slow = TrackSpeedGradient.rgb(for: 0.0)
        let mid = TrackSpeedGradient.rgb(for: 0.45)
        let fast = TrackSpeedGradient.rgb(for: 1.0)

        // Langzaam is groen-dominant; snel is rood-dominant; midden is geel (veel rood + groen).
        #expect(slow.g > slow.r && slow.g > slow.b)
        #expect(mid.r > 0.8 && mid.g > 0.6 && mid.b < 0.2)
        #expect(fast.r > 0.8 && fast.r > fast.g * 3.0)

        let (_, stats) = sampleSkiDay()
        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: stats)
        #expect(maxKmh == 55.0 || maxKmh == 50.0)
    }

    @Test("Snelheidsbuckets groeperen aaneengesloten punten, sluiten liften uit en splitsen over pauzes")
    func speedBucketsGroupAndSkipLifts() {
        let (pts, stats) = sampleSkiDay()
        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: stats)
        let buckets = TrackVisualization.speedBuckets(
            for: pts,
            segments: stats.timelineSegments,
            maxKmh: maxKmh
        )

        #expect(!buckets.isEmpty)
        // Zowel lage (groene) als hoge (rode/oranje) snelheidsbuckets moeten voorkomen op de eerste afdaling.
        let minBucket = buckets.map(\.bucket).min() ?? 99
        let maxBucket = buckets.map(\.bucket).max() ?? 0
        #expect(minBucket <= 3)
        #expect(maxBucket >= 8)
        // Veel compacter dan losse 2-punts lijnen.
        #expect(buckets.count < pts.count / 2)
    }

    @Test("ReplayTimelineModel comprimeert lange pauzes en interpoleert positie & segmenten nauwkeurig")
    func timelineCompressesLunchAndInterpolates() throws {
        let (pts, stats) = sampleSkiDay()
        let timeline = ReplayTimelineModel(points: pts, segments: stats.timelineSegments)

        #expect(!timeline.isEmpty)
        // Echte klokduur is > 4400 s door lunch van 3600 s; gecomprimeerde duur moet < 1000 s zijn.
        #expect(timeline.totalCompressedSeconds < 1000.0)
        #expect(timeline.blocks.count == stats.timelineSegments.count)

        let startSample = try #require(timeline.sample(at: 0.0))
        let endSample = try #require(timeline.sample(at: 1.0))
        #expect(abs(startSample.lat - pts[0].lat) < 0.0001)
        #expect(abs(endSample.lat - pts[pts.count - 1].lat) < 0.0001)

        // Springen naar volgende en vorige segmenten in chronologische volgorde.
        let firstSeg = try #require(timeline.blocks.first?.segment)
        let nextSeg = try #require(timeline.nextSegment(after: timeline.progress(for: firstSeg)))
        #expect(nextSeg.startT > firstSeg.startT)
        let prevSeg = timeline.previousSegment(before: timeline.progress(for: nextSeg))
        #expect(prevSeg?.id == firstSeg.id)
    }

    @Test("TrackVisualization.styledGeoJSON bouwt geldige GeoJSON met pistekleuren, liften en snelheidsverloop")
    func styledGeoJSONProducesValidFeatures() throws {
        let (pts, stats) = sampleSkiDay()
        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: stats)

        let firstRun = try #require(stats.runs.first)
        let redMatch = TrackSegmentMatch(
            segmentId: firstRun.id,
            kind: "run",
            key: "36",
            name: "Talabfahrt 36",
            ref: "36",
            colorHex: "#dc2626",
            shape: "circle",
            difficultyLabel: "Rood",
            liftType: nil,
            typeLabel: nil,
            confidence: 0.92,
            midpoint: [11.951, 47.251],
            bounds: nil
        )

        let pisteGeo = TrackVisualization.styledGeoJSON(
            points: pts,
            segments: stats.timelineSegments,
            matches: [firstRun.id: redMatch],
            mode: .piste,
            maxKmh: maxKmh,
            dark: false
        )
        let pisteObj = try #require(try JSONSerialization.jsonObject(with: Data(pisteGeo.utf8)) as? [String: Any])
        let pisteFeatures = try #require(pisteObj["features"] as? [[String: Any]])
        let pisteKinds = Set(pisteFeatures.compactMap { ($0["properties"] as? [String: Any])?["kind"] as? String })
        let pisteColors = Set(pisteFeatures.compactMap { ($0["properties"] as? [String: Any])?["color"] as? String })
        #expect(pisteKinds.contains("run"))
        #expect(pisteKinds.contains("lift"))
        #expect(pisteColors.contains("#dc2626"))
        #expect(pisteColors.contains("#16a34a")) // startpunt

        let speedGeo = TrackVisualization.styledGeoJSON(
            points: pts,
            segments: stats.timelineSegments,
            matches: [firstRun.id: redMatch],
            mode: .speed,
            maxKmh: maxKmh,
            dark: false
        )
        let speedObj = try #require(try JSONSerialization.jsonObject(with: Data(speedGeo.utf8)) as? [String: Any])
        let speedFeatures = try #require(speedObj["features"] as? [[String: Any]])
        let speedKinds = Set(speedFeatures.compactMap { ($0["properties"] as? [String: Any])?["kind"] as? String })
        #expect(speedKinds.contains("speed"))
        #expect(speedKinds.contains("lift"))
    }
}

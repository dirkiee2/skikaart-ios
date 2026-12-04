import Foundation

/// Kleurweergave voor een opgenomen of geïmporteerde skidag op de kaart.
public enum TrackColorMode: String, CaseIterable, Sendable, Equatable, Identifiable {
    case piste
    case speed

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .piste: return "Pistes & liften"
        case .speed: return "Snelheid"
        }
    }

    public var shortLabel: String {
        switch self {
        case .piste: return "Pistes"
        case .speed: return "Snelheid"
        }
    }

    public var systemImage: String {
        switch self {
        case .piste: return "figure.skiing.downhill"
        case .speed: return "gauge.with.needle.fill"
        }
    }
}

/// Vloeiende groen -> geel -> oranje -> rood snelheidsschaal voor de skiroute.
public enum TrackSpeedGradient {
    public static let bucketCount = 12

    private struct Stop {
        let pos: Double
        let r: Double
        let g: Double
        let b: Double
    }

    private static let stops: [Stop] = [
        Stop(pos: 0.00, r: 0.086, g: 0.639, b: 0.290), // #16a34a — diep groen (langzaam / glijden)
        Stop(pos: 0.22, r: 0.396, g: 0.639, b: 0.051), // #65a30d — limoen
        Stop(pos: 0.45, r: 0.918, g: 0.702, b: 0.031), // #eab308 — warm geel
        Stop(pos: 0.68, r: 0.976, g: 0.451, b: 0.086), // #f97316 — levendig oranje
        Stop(pos: 0.86, r: 0.937, g: 0.267, b: 0.267), // #ef4444 — fel rood
        Stop(pos: 1.00, r: 0.863, g: 0.149, b: 0.149), // #dc2626 — diep rood (topsnelheid)
    ]

    /// Bepaalt een nette bovengrens (km/u) op basis van de topsnelheid van de dag (afgerond op 5 km/u, 35...90 km/u).
    public static func scaleMaxKmh(for stats: DayStats) -> Double {
        let topKmh = stats.effectiveTopSpeed * 3.6
        guard topKmh > 1 else { return 50.0 }
        let rounded = ceil(topKmh / 5.0) * 5.0
        return min(90.0, max(35.0, rounded))
    }

    /// Geïnterpoleerde RGB-waarden (0...1) voor een genormaliseerde snelheid `0...1`.
    public static func rgb(for rawFraction: Double) -> (r: Double, g: Double, b: Double) {
        let f = min(1.0, max(0.0, rawFraction))
        for idx in 0..<(stops.count - 1) {
            let a = stops[idx]
            let b = stops[idx + 1]
            if f <= b.pos {
                let span = max(0.0001, b.pos - a.pos)
                let t = (f - a.pos) / span
                return (
                    r: a.r + (b.r - a.r) * t,
                    g: a.g + (b.g - a.g) * t,
                    b: a.b + (b.b - a.b) * t
                )
            }
        }
        let last = stops[stops.count - 1]
        return (last.r, last.g, last.b)
    }

    public static func hex(for rawFraction: Double) -> String {
        let c = rgb(for: rawFraction)
        let ri = Int((c.r * 255.0).rounded())
        let gi = Int((c.g * 255.0).rounded())
        let bi = Int((c.b * 255.0).rounded())
        return String(format: "#%02x%02x%02x", ri, gi, bi)
    }

    public static func fraction(speedMs: Double, maxKmh: Double) -> Double {
        let kmh = max(0.0, speedMs * 3.6)
        let cap = max(15.0, maxKmh)
        return min(1.0, max(0.0, kmh / cap))
    }

    public static func hex(speedMs: Double, maxKmh: Double) -> String {
        hex(for: fraction(speedMs: speedMs, maxKmh: maxKmh))
    }

    public static func bucketIndex(speedMs: Double, maxKmh: Double) -> Int {
        let f = fraction(speedMs: speedMs, maxKmh: maxKmh)
        return min(bucketCount - 1, max(0, Int((f * Double(bucketCount - 1)).rounded())))
    }

    public static func bucketHex(_ bucket: Int) -> String {
        let clamped = min(bucketCount - 1, max(0, bucket))
        return hex(for: Double(clamped) / Double(bucketCount - 1))
    }

    /// 3-punts gladdere snelheidsreeks (m/s) per GPS-punt zodat de kleurovergang rustig en zonder flikkering loopt.
    public static func smoothedSpeeds(for points: [TrackPoint]) -> [Double] {
        guard !points.isEmpty else { return [] }
        var raw = [Double](repeating: 0, count: points.count)
        for i in 0..<points.count {
            if let spd = points[i].speed, spd.isFinite, spd >= 0, spd < 45.0 {
                raw[i] = spd
            } else if i > 0 {
                let dt = (points[i].t - points[i - 1].t) / 1000.0
                if dt > 0.2 && dt <= 60 {
                    let v = TrackAnalyzer.meters(points[i - 1], points[i]) / dt
                    raw[i] = min(45.0, max(0.0, v))
                }
            }
        }
        guard points.count >= 3 else { return raw }
        var out = raw
        for i in 1..<(points.count - 1) {
            let dtPrev = (points[i].t - points[i - 1].t) / 1000.0
            let dtNext = (points[i + 1].t - points[i].t) / 1000.0
            if dtPrev <= 60 && dtNext <= 60 {
                out[i] = (raw[i - 1] + raw[i] * 2.0 + raw[i + 1]) / 4.0
            }
        }
        return out
    }
}

/// Aaneengesloten stuk GPS-spoor met één snelheidskleur-bucket (voorkomt duizenden losse 2-punts polylines).
public struct SpeedPolylineBucket: Sendable, Equatable, Identifiable {
    public let id: Int
    public let bucket: Int
    public let hexColor: String
    public let startIndex: Int
    public let endIndex: Int
}

/// Genormaliseerde positie van één afdaling of liftrit op de interactieve tijdlijn (`0...1`).
public struct ReplayTimelineBlock: Sendable, Equatable, Identifiable {
    public var id: String { segment.id }
    public let segment: TrackSegment
    public let startFraction: Double
    public let endFraction: Double
}

/// Geïnterpoleerde momentopname op een willekeurig punt (`0...1`) langs de tijdlijn van de skidag.
public struct ReplaySample: Sendable, Equatable {
    public let progress: Double
    public let pointIndex: Int
    public let lat: Double
    public let lon: Double
    public let alt: Double?
    public let speedMs: Double
    public let timestampMs: Double
    public let activeSegment: TrackSegment?
    public let isPausedGap: Bool
}

/// Tijdlijnmodel met automatische pauzecompressie (lange lunchpauzes glijden vlot door tijdens Play,
/// terwijl elke afdaling en liftrit op zijn echte proportionele snelheid afspeelt).
public struct ReplayTimelineModel: Sendable, Equatable {
    public let points: [TrackPoint]
    public let smoothedSpeeds: [Double]
    public let segments: [TrackSegment]
    public let cumulativeSeconds: [Double]
    public let totalCompressedSeconds: Double
    public let blocks: [ReplayTimelineBlock]

    public var isEmpty: Bool {
        points.count < 2 || totalCompressedSeconds <= 0
    }

    public init(points: [TrackPoint], segments: [TrackSegment]) {
        self.points = points
        self.smoothedSpeeds = TrackSpeedGradient.smoothedSpeeds(for: points)
        let sortedSegments = segments.sorted { $0.startT < $1.startT }
        self.segments = sortedSegments

        guard points.count >= 2 else {
            self.cumulativeSeconds = points.isEmpty ? [] : [0.0]
            self.totalCompressedSeconds = 0
            self.blocks = []
            return
        }

        var cum = [Double](repeating: 0.0, count: points.count)
        for i in 1..<points.count {
            let dt = max(0.0, (points[i].t - points[i - 1].t) / 1000.0)
            let step: Double
            if dt <= 60.0 {
                step = max(0.1, dt)
            } else {
                // Lange pauzes (bijv. lunch) worden gecomprimeerd naar hooguit 18 tijdlijnseconden (~0,3 s bij 60×).
                step = min(18.0, 6.0 + log2(dt / 60.0) * 3.0)
            }
            cum[i] = cum[i - 1] + step
        }

        let total = max(0.1, cum[points.count - 1])
        self.cumulativeSeconds = cum
        self.totalCompressedSeconds = total

        self.blocks = sortedSegments.compactMap { seg in
            guard seg.from >= 0, seg.to < points.count, seg.from < seg.to else { return nil }
            let startF = cum[seg.from] / total
            let endF = cum[seg.to] / total
            guard endF > startF else { return nil }
            return ReplayTimelineBlock(segment: seg, startFraction: startF, endFraction: endF)
        }
    }

    /// Geïnterpoleerde positie, snelheid, hoogte en actief segment op `progress` (`0...1`).
    public func sample(at rawProgress: Double) -> ReplaySample? {
        guard points.count >= 2, totalCompressedSeconds > 0 else { return nil }
        let p = min(1.0, max(0.0, rawProgress))
        let targetSec = p * totalCompressedSeconds

        // Binair zoeken in cumulativeSeconds voor O(log N) vloeiend scrubben.
        var lo = 0
        var hi = points.count - 1
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if cumulativeSeconds[mid] <= targetSec {
                lo = mid
            } else {
                hi = mid
            }
        }

        let a = points[lo]
        let b = points[hi]
        let segSpan = max(0.0001, cumulativeSeconds[hi] - cumulativeSeconds[lo])
        let f = min(1.0, max(0.0, (targetSec - cumulativeSeconds[lo]) / segSpan))

        let rawDt = (b.t - a.t) / 1000.0
        let isPause = rawDt > 60.0
        let lat = isPause ? (f < 0.5 ? a.lat : b.lat) : (a.lat + (b.lat - a.lat) * f)
        let lon = isPause ? (f < 0.5 ? a.lon : b.lon) : (a.lon + (b.lon - a.lon) * f)
        let alt: Double? = {
            switch (a.alt, b.alt) {
            case let (ha?, hb?): return ha + (hb - ha) * f
            case let (ha?, nil): return ha
            case let (nil, hb?): return hb
            case (nil, nil): return nil
            }
        }()
        let speedA = lo < smoothedSpeeds.count ? smoothedSpeeds[lo] : 0
        let speedB = hi < smoothedSpeeds.count ? smoothedSpeeds[hi] : speedA
        let speedMs = isPause ? 0.0 : (speedA + (speedB - speedA) * f)
        let timestampMs = a.t + (b.t - a.t) * f

        let activeSeg = segments.first { seg in
            timestampMs >= seg.startT && timestampMs <= seg.endT
        }

        return ReplaySample(
            progress: p,
            pointIndex: lo,
            lat: lat,
            lon: lon,
            alt: alt,
            speedMs: speedMs,
            timestampMs: timestampMs,
            activeSegment: activeSeg,
            isPausedGap: isPause
        )
    }

    public func progress(forPointIndex index: Int) -> Double {
        guard !cumulativeSeconds.isEmpty, totalCompressedSeconds > 0 else { return 0 }
        let clamped = min(cumulativeSeconds.count - 1, max(0, index))
        return cumulativeSeconds[clamped] / totalCompressedSeconds
    }

    public func progress(for segment: TrackSegment) -> Double {
        progress(forPointIndex: segment.from)
    }

    public func nextSegment(after currentProgress: Double) -> TrackSegment? {
        blocks.first { $0.startFraction > currentProgress + 0.003 }?.segment
    }

    public func previousSegment(before currentProgress: Double) -> TrackSegment? {
        blocks.last { $0.startFraction < currentProgress - 0.008 }?.segment
    }
}

/// Bouwt geoptimaliseerde snelheidsbuckets en gestijlde GeoJSON voor zowel Apple MapKit als MapLibre.
public enum TrackVisualization {
    public static func liftColorHex(dark: Bool) -> String {
        dark ? "#cbd5e1" : "#334155"
    }

    public static func pisteColorHex(
        for segment: TrackSegment,
        matches: [String: TrackSegmentMatch],
        dark: Bool
    ) -> String {
        if let hex = matches[segment.id]?.colorHex, !hex.isEmpty {
            return hex
        }
        return dark ? "#38bdf8" : "#007aff"
    }

    /// Groepeert opeenvolgende niet-lift GPS-punten met dezelfde snelheidskleur-bucket tot vloeiende polylines.
    public static func speedBuckets(
        for points: [TrackPoint],
        segments: [TrackSegment],
        maxKmh: Double
    ) -> [SpeedPolylineBucket] {
        guard points.count >= 2 else { return [] }
        let speeds = TrackSpeedGradient.smoothedSpeeds(for: points)

        // Markeer lift-intervallen zodat liften als duidelijke gestippelde lijnen blijven staan i.p.v. groene snelheidsblokken.
        var isLiftPoint = [Bool](repeating: false, count: points.count)
        for seg in segments where seg.kind == .lift {
            let from = max(0, seg.from)
            let to = min(points.count - 1, seg.to)
            if from < to {
                for idx in from..<to {
                    isLiftPoint[idx] = true
                }
            }
        }

        var result: [SpeedPolylineBucket] = []
        var nextId = 0
        var runStart: Int?
        var runBucket: Int = 0

        for idx in 0..<(points.count - 1) {
            let gapMs = points[idx + 1].t - points[idx].t
            let excluded = isLiftPoint[idx] || gapMs > 300_000
            if excluded {
                if let start = runStart, idx > start {
                    result.append(SpeedPolylineBucket(
                        id: nextId,
                        bucket: runBucket,
                        hexColor: TrackSpeedGradient.bucketHex(runBucket),
                        startIndex: start,
                        endIndex: idx
                    ))
                    nextId += 1
                }
                runStart = nil
                continue
            }

            let segSpeed = (speeds[idx] + speeds[idx + 1]) / 2.0
            let bucket = TrackSpeedGradient.bucketIndex(speedMs: segSpeed, maxKmh: maxKmh)

            if let start = runStart {
                if bucket != runBucket {
                    // Sluit het vorige stuk exact op `idx` zodat het volgende stuk ook op `idx` begint (geen kieren).
                    result.append(SpeedPolylineBucket(
                        id: nextId,
                        bucket: runBucket,
                        hexColor: TrackSpeedGradient.bucketHex(runBucket),
                        startIndex: start,
                        endIndex: idx
                    ))
                    nextId += 1
                    runStart = idx
                    runBucket = bucket
                }
            } else {
                runStart = idx
                runBucket = bucket
            }
        }

        if let start = runStart, (points.count - 1) > start {
            result.append(SpeedPolylineBucket(
                id: nextId,
                bucket: runBucket,
                hexColor: TrackSpeedGradient.bucketHex(runBucket),
                startIndex: start,
                endIndex: points.count - 1
            ))
        }

        return result
    }

    /// Bouwt een rijke GeoJSON FeatureCollection voor MapLibre (pistekleuren + duidelijke liften óf snelheidsverloop groen->rood).
    public static func styledGeoJSON(
        points: [TrackPoint],
        segments: [TrackSegment],
        matches: [String: TrackSegmentMatch],
        mode: TrackColorMode,
        maxKmh: Double,
        dark: Bool
    ) -> String {
        guard points.count >= 2 else { return MapSourcesSnapshot.emptyGeoJSON }
        var features: [String] = []
        let liftHex = liftColorHex(dark: dark)

        switch mode {
        case .piste:
            // 1. Subtiele basislijn voor korte verbindingen/pauzes (of volledige lijn wanneer nog geen afdalingen/liften).
            let baseSessions = splitByPause(points)
            let baseColor = dark ? "#94a3b8" : "#64748b"
            for session in baseSessions {
                if segments.isEmpty {
                    let fallbackColor = dark ? "#38bdf8" : "#007aff"
                    features.append(lineFeature(points: session, kind: "run", color: fallbackColor, width: 4.5, casingWidth: 7.5, opacity: 1.0))
                } else {
                    features.append(lineFeature(points: session, kind: "base", color: baseColor, width: 2.5, casingWidth: 5.0, opacity: 0.5))
                }
            }

            // 2. Liften eerst (duidelijk gestippeld), daarna afdalingen in hun pistekleur er bovenop.
            for seg in segments where seg.kind == .lift {
                let slice = slicePoints(points, from: seg.from, to: seg.to)
                if slice.count >= 2 {
                    features.append(lineFeature(points: slice, kind: "lift", color: liftHex, width: 3.0, casingWidth: 5.5, opacity: 0.95))
                }
            }
            for seg in segments where seg.kind == .run {
                let slice = slicePoints(points, from: seg.from, to: seg.to)
                if slice.count >= 2 {
                    let hex = pisteColorHex(for: seg, matches: matches, dark: dark)
                    features.append(lineFeature(points: slice, kind: "run", color: hex, width: 4.8, casingWidth: 8.0, opacity: 1.0))
                }
            }

        case .speed:
            // 1. Liften als subtiele gestippelde lijn voor oriëntatie.
            for seg in segments where seg.kind == .lift {
                let slice = slicePoints(points, from: seg.from, to: seg.to)
                if slice.count >= 2 {
                    features.append(lineFeature(points: slice, kind: "lift", color: liftHex, width: 2.6, casingWidth: 5.0, opacity: 0.75))
                }
            }
            // 2. Snelheidsbuckets van groen naar rood.
            let buckets = speedBuckets(for: points, segments: segments, maxKmh: maxKmh)
            for b in buckets {
                let slice = slicePoints(points, from: b.startIndex, to: b.endIndex)
                if slice.count >= 2 {
                    features.append(lineFeature(points: slice, kind: "speed", color: b.hexColor, width: 4.8, casingWidth: 8.0, opacity: 1.0))
                }
            }
        }

        // 3. Start- (groen) en eindpunt (rood).
        if let first = points.first {
            features.append(pointFeature(lon: first.lon, lat: first.lat, color: "#16a34a", radius: 6.5))
        }
        if let last = points.last {
            features.append(pointFeature(lon: last.lon, lat: last.lat, color: "#dc2626", radius: 6.5))
        }

        guard !features.isEmpty else { return MapSourcesSnapshot.emptyGeoJSON }
        return #"{"type":"FeatureCollection","features":["# + features.joined(separator: ",") + "]}"
    }

    private static func splitByPause(_ points: [TrackPoint]) -> [[TrackPoint]] {
        guard points.count >= 2 else { return [] }
        var lines: [[TrackPoint]] = []
        var cur: [TrackPoint] = [points[0]]
        for idx in 1..<points.count {
            if points[idx].t - points[idx - 1].t > 300_000 {
                if cur.count >= 2 { lines.append(cur) }
                cur = [points[idx]]
            } else {
                cur.append(points[idx])
            }
        }
        if cur.count >= 2 { lines.append(cur) }
        return lines
    }

    private static func slicePoints(_ points: [TrackPoint], from: Int, to: Int) -> [TrackPoint] {
        guard from >= 0, to < points.count, from < to else { return [] }
        return Array(points[from...to])
    }

    private static func lineFeature(
        points: [TrackPoint],
        kind: String,
        color: String,
        width: Double,
        casingWidth: Double,
        opacity: Double
    ) -> String {
        let coords = points.map { "[\($0.lon),\($0.lat)]" }.joined(separator: ",")
        return #"{"type":"Feature","geometry":{"type":"LineString","coordinates":["#
            + coords
            + #"]},"properties":{"kind":"\#(kind)","color":"\#(color)","width":\#(width),"casingWidth":\#(casingWidth),"opacity":\#(opacity)}}"#
    }

    private static func pointFeature(lon: Double, lat: Double, color: String, radius: Double) -> String {
        #"{"type":"Feature","geometry":{"type":"Point","coordinates":[\#(lon),\#(lat)]},"properties":{"color":"\#(color)","radius":\#(radius)}}"#
    }
}

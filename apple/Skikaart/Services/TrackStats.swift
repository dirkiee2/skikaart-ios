import Foundation

/// GPS-punt in exact hetzelfde 6-elementen JSON-arrayformaat als de React Native-app:
/// `[tijd (ms), lengte, breedte, hoogte (m of null), snelheid (m/s of null), nauwkeurigheid (m of null)]`.
public struct TrackPoint: Sendable, Equatable, Codable {
    public let t: Double
    public let lon: Double
    public let lat: Double
    public let alt: Double?
    public let speed: Double?
    public let acc: Double?

    public init(t: Double, lon: Double, lat: Double, alt: Double?, speed: Double?, acc: Double?) {
        self.t = t
        self.lon = lon
        self.lat = lat
        self.alt = alt
        self.speed = speed
        self.acc = acc
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        t = try container.decode(Double.self)
        lon = try container.decode(Double.self)
        lat = try container.decode(Double.self)
        alt = try container.decodeIfPresent(Double.self)
        speed = try container.decodeIfPresent(Double.self)
        acc = try container.decodeIfPresent(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(t)
        try container.encode(lon)
        try container.encode(lat)
        try container.encode(alt)
        try container.encode(speed)
        try container.encode(acc)
    }
}

public enum TrackSegmentKind: String, Sendable, Equatable, Codable {
    case run
    case lift
}

public struct TrackSegment: Sendable, Equatable, Identifiable {
    public var id: String { "\(kind.rawValue)-\(from)-\(to)" }
    public let kind: TrackSegmentKind
    public let from: Int
    public let to: Int
    public let startT: Double
    public let endT: Double
    public let meters: Double
    public let vertical: Double
    public let topSpeed: Double
}

public struct DayStats: Sendable, Equatable {
    public let points: [TrackPoint]
    public let runs: [TrackSegment]
    public let lifts: [TrackSegment]
    public let skiMeters: Double
    public let totalMeters: Double
    public let vertical: Double
    public let topSpeed: Double
    public let overallTopSpeed: Double
    public let avgMovingSpeed: Double
    public let currentSpeed: Double
    public let maxAlt: Double?
    public let skiSeconds: Double
    public let movingSeconds: Double
    public let totalSeconds: Double
    public let startT: Double?
    public let endT: Double?

    public var hasSkiActivity: Bool {
        !runs.isEmpty || !lifts.isEmpty
    }

    public var effectiveMeters: Double {
        skiMeters > 0 ? skiMeters : totalMeters
    }

    public var effectiveTopSpeed: Double {
        topSpeed > 0 ? topSpeed : overallTopSpeed
    }

    public var effectiveDurationSeconds: Double {
        if skiSeconds > 0 { return skiSeconds }
        if movingSeconds > 0 { return movingSeconds }
        return totalSeconds
    }

    public var timelineSegments: [TrackSegment] {
        (runs + lifts).sorted { $0.startT < $1.startT }
    }
}

/// Compacte samenvatting van één opgenomen dag voor de daglijst in het tabblad "Skidag".
public struct TrackDaySummary: Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String
    public let areaId: String?
    public let pointCount: Int
    public let runCount: Int
    public let liftCount: Int
    public let skiMeters: Double
    public let totalMeters: Double
    public let vertical: Double
    public let topSpeed: Double
    public let durationSeconds: Double
    public let startT: Double?
    public let endT: Double?

    public var displayMeters: Double {
        skiMeters > 0 ? skiMeters : totalMeters
    }

    public init(date: String, areaId: String?, stats: DayStats) {
        self.date = date
        self.areaId = areaId
        self.pointCount = stats.points.count
        self.runCount = stats.runs.count
        self.liftCount = stats.lifts.count
        self.skiMeters = stats.skiMeters
        self.totalMeters = stats.totalMeters
        self.vertical = stats.vertical
        self.topSpeed = stats.effectiveTopSpeed
        self.durationSeconds = stats.effectiveDurationSeconds
        self.startT = stats.startT
        self.endT = stats.endT
    }
}

/// Volledige gegevens van één opgenomen dag voor het dagdetailscherm en de kaartweergave.
public struct TrackDayData: Sendable, Equatable {
    public let date: String
    public let areaId: String?
    public let points: [TrackPoint]
    public let stats: DayStats
    public let trackGeoJSON: String
}

public struct DayFile: Codable, Sendable, Equatable {
    public let date: String
    public var areaId: String?
    public var points: [TrackPoint]

    public init(date: String, areaId: String?, points: [TrackPoint]) {
        self.date = date
        self.areaId = areaId
        self.points = points
    }
}

public struct TrackingStateFile: Codable, Sendable, Equatable {
    public let areaId: String?
    public let startedAt: Double
}

/// Analyseert een skidag uit GPS-punten: ski-afdalingen en liftritten volgens `src/tracking/stats.ts`,
/// aangevuld met algemene afstands-, snelheids- en duurstatistieken (ook op vlak terrein).
public enum TrackAnalyzer {
    private static let earthRadius = 6_371_008.8
    private static let degToRad = Double.pi / 180.0
    /// Hoger dan 36 m/s (±130 km/u) is een onrealistische skisnelheid.
    private static let maxSkiSpeed = 36.0
    /// Boven 50 m/s (180 km/u) beschouwen we een GPS-snelheid als meetfout.
    private static let maxGeneralSpeed = 50.0
    /// Boven 54 m/s (±194 km/u) is een GPS-sprong tussen opeenvolgende punten.
    private static let maxJumpSpeed = 54.0

    public static func meters(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let x = (b.lon - a.lon) * degToRad * cos(((a.lat + b.lat) / 2.0) * degToRad)
        let y = (b.lat - a.lat) * degToRad
        return hypot(x, y) * earthRadius
    }

    public static func analyzeDay(_ raw: [TrackPoint], heightsIn: [Double?]? = nil) -> DayStats {
        // 1. Slechte metingen weg: onnauwkeurig, dubbel of onmogelijk grote GPS-sprong.
        // Punten zonder geldige hoogte blijven wél behouden voor afstand, snelheid en kaartspoor.
        var pts: [TrackPoint] = []
        var rawHeights: [Double?] = []
        pts.reserveCapacity(raw.count)
        rawHeights.reserveCapacity(raw.count)

        for (i, p) in raw.enumerated() {
            if let acc = p.acc, acc > 65 { continue }
            if let prev = pts.last {
                let dt = (p.t - prev.t) / 1000.0
                if dt <= 0 { continue }
                if meters(prev, p) / dt > maxJumpSpeed { continue }
            }
            let hOpt = (heightsIn != nil && i < heightsIn!.count) ? (heightsIn![i] ?? p.alt) : p.alt
            let finiteH = hOpt.flatMap { $0.isFinite ? $0 : nil }
            pts.append(p)
            rawHeights.append(finiteH)
        }

        if pts.count < 2 {
            let singleSpeed: Double
            if let spd = pts.last?.speed, spd >= 0, spd < maxGeneralSpeed {
                singleSpeed = spd
            } else {
                singleSpeed = 0
            }
            return DayStats(
                points: pts,
                runs: [],
                lifts: [],
                skiMeters: 0,
                totalMeters: 0,
                vertical: 0,
                topSpeed: 0,
                overallTopSpeed: singleSpeed,
                avgMovingSpeed: 0,
                currentSpeed: singleSpeed,
                maxAlt: rawHeights.compactMap { $0 }.max(),
                skiSeconds: 0,
                movingSeconds: 0,
                totalSeconds: 0,
                startT: pts.first?.t,
                endT: pts.last?.t
            )
        }

        // 1b. Algemene dagstatistieken over alle geldige GPS-punten (werken ook op vlakke wegen).
        var totalMeters = 0.0
        var overallTopSpeed = 0.0
        var movingSeconds = 0.0
        var activeSessionSeconds = 0.0

        for idx in 0..<(pts.count - 1) {
            let a = pts[idx]
            let b = pts[idx + 1]
            let dt = (b.t - a.t) / 1000.0
            guard dt > 0 else { continue }

            // Korte pauzes binnen dezelfde sessie (tot 5 min) tellen mee in de opnameduur.
            if dt <= 300 {
                activeSessionSeconds += dt
            }

            let d = meters(a, b)
            // Negeer lange onderbrekingen (> 2 min) zodat hervatten op een andere plek geen sprong optelt.
            if dt <= 120 {
                let derivedV = d / dt
                let reportedV: Double? = {
                    if let spd = b.speed, spd >= 0, spd < maxGeneralSpeed { return spd }
                    return nil
                }()
                let effectiveV = reportedV ?? (derivedV < maxGeneralSpeed ? derivedV : 0)

                // Filter stilstand-drift weg: tel pas meters bij echte beweging.
                if d >= 2.0 && (effectiveV >= 0.4 || derivedV >= 0.4) {
                    totalMeters += d
                    movingSeconds += dt
                } else if let rv = reportedV, rv >= 0.6 {
                    totalMeters += d
                    movingSeconds += dt
                }

                if let rv = reportedV {
                    overallTopSpeed = max(overallTopSpeed, rv)
                } else if dt >= 1.5 && derivedV < maxGeneralSpeed {
                    overallTopSpeed = max(overallTopSpeed, derivedV)
                }
            }
        }

        // Controleer ook het eerste punt voor directe Doppler-snelheid.
        if let firstSpd = pts.first?.speed, firstSpd >= 0, firstSpd < maxGeneralSpeed {
            overallTopSpeed = max(overallTopSpeed, firstSpd)
        }

        let currentSpeed: Double = {
            if let last = pts.last, let spd = last.speed, spd >= 0, spd < maxGeneralSpeed {
                return spd
            }
            let a = pts[pts.count - 2]
            let b = pts[pts.count - 1]
            let dt = (b.t - a.t) / 1000.0
            if dt > 0 && dt <= 30 {
                let v = meters(a, b) / dt
                return v < maxGeneralSpeed ? v : 0
            }
            return 0
        }()

        let spanSeconds = max(0.0, ((pts.last?.t ?? 0) - (pts.first?.t ?? 0)) / 1000.0)
        let totalSeconds = activeSessionSeconds > 0 ? activeSessionSeconds : spanSeconds
        let avgMovingSpeed = movingSeconds > 0 ? (totalMeters / movingSeconds) : 0
        let finiteHeights = rawHeights.compactMap { $0 }
        let maxAlt = finiteHeights.max()

        // 2. Hoogte-analyse voor automatische afdaling- en liftherkenning.
        guard pts.count >= 3, let firstFinite = finiteHeights.first else {
            return DayStats(
                points: pts,
                runs: [],
                lifts: [],
                skiMeters: 0,
                totalMeters: totalMeters,
                vertical: 0,
                topSpeed: 0,
                overallTopSpeed: overallTopSpeed,
                avgMovingSpeed: avgMovingSpeed,
                currentSpeed: currentSpeed,
                maxAlt: maxAlt,
                skiSeconds: 0,
                movingSeconds: movingSeconds,
                totalSeconds: totalSeconds,
                startT: pts.first?.t,
                endT: pts.last?.t
            )
        }

        // Vul eventuele losse ontbrekende hoogtes aan met dichtstbijzijnde geldige hoogte.
        var hs = [Double](repeating: firstFinite, count: pts.count)
        var lastKnown = firstFinite
        for i in 0..<pts.count {
            if let h = rawHeights[i] {
                lastKnown = h
            }
            hs[i] = lastKnown
        }

        // Hoogte gladstrijken (±20 s) en per punt de trend bepalen (over ±30 s).
        var smooth = [Double](repeating: 0, count: pts.count)
        for i in 0..<pts.count {
            var sum = 0.0
            var count = 0
            var k = i
            while k >= 0 && pts[i].t - pts[k].t <= 20_000 {
                sum += hs[k]
                count += 1
                k -= 1
            }
            k = i + 1
            while k < pts.count && pts[k].t - pts[i].t <= 20_000 {
                sum += hs[k]
                count += 1
                k += 1
            }
            smooth[i] = sum / Double(max(1, count))
        }

        enum Motion { case down, up, idle }
        var labels = [Motion](repeating: .idle, count: pts.count)
        for i in 0..<pts.count {
            var a = i
            var b = i
            while a > 0 && pts[i].t - pts[a - 1].t <= 30_000 { a -= 1 }
            while b < pts.count - 1 && pts[b + 1].t - pts[i].t <= 30_000 { b += 1 }
            let dt = (pts[b].t - pts[a].t) / 1000.0
            if dt < 10 { continue }
            let vz = (smooth[b] - smooth[a]) / dt
            var dist = 0.0
            if a < b {
                for k in a..<b {
                    dist += meters(pts[k], pts[k + 1])
                }
            }
            let vh = dist / dt
            if vz < -0.25 && vh > 1.5 {
                labels[i] = .down
            } else if vz > 0.25 {
                labels[i] = .up
            }
        }

        // 3. Aaneengesloten stukken; korte pauzes (tot 45 s) binnen een afdaling of liftrit horen erbij.
        var segments: [TrackSegment] = []
        var i = 0
        while i < pts.count {
            let kind = labels[i]
            if kind == .idle {
                i += 1
                continue
            }
            var j = i
            var k = i + 1
            while k < pts.count {
                if labels[k] == kind {
                    j = k
                } else if labels[k] != .idle || pts[k].t - pts[j].t > 45_000 {
                    break
                }
                k += 1
            }

            var dist = 0.0
            var top = 0.0
            if i < j {
                for x in i..<j {
                    let d = meters(pts[x], pts[x + 1])
                    dist += d
                    let dt = (pts[x + 1].t - pts[x].t) / 1000.0
                    let v: Double
                    if let spd = pts[x + 1].speed, spd >= 0 {
                        v = spd
                    } else if dt > 0 {
                        v = d / dt
                    } else {
                        v = 0
                    }
                    if v < maxSkiSpeed {
                        top = max(top, v)
                    }
                }
            }

            let vertical = abs(smooth[j] - smooth[i])
            let segKind: TrackSegmentKind = (kind == .down) ? .run : .lift
            let seg = TrackSegment(
                kind: segKind,
                from: i,
                to: j,
                startT: pts[i].t,
                endT: pts[j].t,
                meters: dist,
                vertical: vertical,
                topSpeed: segKind == .run ? top : 0
            )
            let valid = (segKind == .run) ? (vertical >= 30 && dist >= 150) : (vertical >= 40)
            if valid {
                segments.append(seg)
            }
            i = j + 1
        }

        let runs = segments.filter { $0.kind == .run }
        let lifts = segments.filter { $0.kind == .lift }
        return DayStats(
            points: pts,
            runs: runs,
            lifts: lifts,
            skiMeters: runs.reduce(0.0) { $0 + $1.meters },
            totalMeters: totalMeters,
            vertical: runs.reduce(0.0) { $0 + $1.vertical },
            topSpeed: runs.reduce(0.0) { max($0, $1.topSpeed) },
            overallTopSpeed: overallTopSpeed,
            avgMovingSpeed: avgMovingSpeed,
            currentSpeed: currentSpeed,
            maxAlt: maxAlt,
            skiSeconds: runs.reduce(0.0) { $0 + ($1.endT - $1.startT) / 1000.0 },
            movingSeconds: movingSeconds,
            totalSeconds: totalSeconds,
            startT: pts.first?.t,
            endT: pts.last?.t
        )
    }

    /// Bouwt een GeoJSON FeatureCollection voor een GPS-spoor en splitst losse sessies (> 5 min pauze) in aparte lijnen.
    public static func geoJSON(for points: [TrackPoint]) -> String {
        guard points.count >= 2 else { return MapSourcesSnapshot.emptyGeoJSON }
        var lines: [[TrackPoint]] = []
        var current: [TrackPoint] = [points[0]]
        for idx in 1..<points.count {
            let prev = points[idx - 1]
            let pt = points[idx]
            let gapSec = (pt.t - prev.t) / 1000.0
            if gapSec > 300 {
                if current.count >= 2 {
                    lines.append(current)
                }
                current = [pt]
            } else {
                current.append(pt)
            }
        }
        if current.count >= 2 {
            lines.append(current)
        }
        guard !lines.isEmpty else { return MapSourcesSnapshot.emptyGeoJSON }
        if lines.count == 1, let only = lines.first {
            let coords = only.map { "[\($0.lon),\($0.lat)]" }.joined(separator: ",")
            return #"{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"LineString","coordinates":["# + coords + #"]},"properties":{}}]}"#
        }
        let multi = lines.map { line in
            "[" + line.map { "[\($0.lon),\($0.lat)]" }.joined(separator: ",") + "]"
        }.joined(separator: ",")
        return #"{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"MultiLineString","coordinates":["# + multi + #"]},"properties":{}}]}"#
    }

    /// Kaartgrenzen (`[w, s, e, n]`) rond een lijst GPS-punten om de camera passend te zoomen.
    public static func bounds(for points: [TrackPoint]) -> [Double]? {
        guard !points.isEmpty else { return nil }
        var w = 180.0, s = 90.0, e = -180.0, n = -90.0
        for p in points {
            w = min(w, p.lon); e = max(e, p.lon)
            s = min(s, p.lat); n = max(n, p.lat)
        }
        let padLon = max(0.0025, (e - w) * 0.12)
        let padLat = max(0.0018, (n - s) * 0.12)
        return [w - padLon, s - padLat, e + padLon, n + padLat]
    }

    /// Gelijkmatig bemonsterde GPS-coördinaten (`[lon, lat]`) voor één segment.
    public static func sampledCoords(for segment: TrackSegment, in points: [TrackPoint], maxPoints: Int = 20) -> [[Double]] {
        guard segment.from >= 0, segment.to < points.count, segment.from <= segment.to else { return [] }
        let count = segment.to - segment.from + 1
        if count <= maxPoints {
            return (segment.from...segment.to).map { [points[$0].lon, points[$0].lat] }
        }
        let step = Double(count - 1) / Double(max(1, maxPoints - 1))
        var out: [[Double]] = []
        out.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let idx = min(segment.to, segment.from + Int((Double(i) * step).rounded()))
            out.append([points[idx].lon, points[idx].lat])
        }
        return out
    }

    /// Kaartgrenzen (`[w, s, e, n]`) voor één opgenomen segment.
    public static func bounds(for segment: TrackSegment, in points: [TrackPoint]) -> [Double]? {
        guard segment.from >= 0, segment.to < points.count, segment.from <= segment.to else { return nil }
        return bounds(for: Array(points[segment.from...segment.to]))
    }

    public static func formatDuration(_ seconds: Double) -> String {
        let totalSecs = max(0, Int(seconds.rounded()))
        if totalSecs > 0 && totalSecs < 60 {
            return "< 1 min"
        }
        let m = totalSecs / 60
        if m < 60 { return "\(m) min" }
        return "\(m / 60) u \(m % 60) min"
    }

    public static func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return "\(Int(meters.rounded())) m"
    }

    public static func formatKmh(_ ms: Double) -> String {
        "\(Int((ms * 3.6).rounded())) km/u"
    }

    public static func todayDateString(_ date: Date = Date()) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
}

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
    public let vertical: Double
    public let topSpeed: Double
    public let maxAlt: Double?
    public let skiSeconds: Double
    public let startT: Double?
    public let endT: Double?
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

/// Analyseert een skidag uit GPS-punten: exacte Swift-port van `src/tracking/stats.ts`.
public enum TrackAnalyzer {
    private static let earthRadius = 6_371_008.8
    private static let degToRad = Double.pi / 180.0
    /// Hoger dan 36 m/s (±130 km/u) is een GPS-meetfout.
    private static let maxSpeed = 36.0

    public static func meters(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let x = (b.lon - a.lon) * degToRad * cos(((a.lat + b.lat) / 2.0) * degToRad)
        let y = (b.lat - a.lat) * degToRad
        return hypot(x, y) * earthRadius
    }

    public static func analyzeDay(_ raw: [TrackPoint], heightsIn: [Double?]? = nil) -> DayStats {
        // 1. Slechte metingen weg: onnauwkeurig, dubbel of onmogelijk snel.
        var pts: [TrackPoint] = []
        var hs: [Double] = []
        pts.reserveCapacity(raw.count)
        hs.reserveCapacity(raw.count)

        for (i, p) in raw.enumerated() {
            if let acc = p.acc, acc > 50 { continue }
            let hOpt = (heightsIn != nil && i < heightsIn!.count) ? (heightsIn![i] ?? p.alt) : p.alt
            guard let h = hOpt, h.isFinite else { continue }
            if let prev = pts.last {
                let dt = (p.t - prev.t) / 1000.0
                if dt <= 0 { continue }
                if meters(prev, p) / dt > maxSpeed * 1.5 { continue }
            }
            pts.append(p)
            hs.append(h)
        }

        if pts.count < 3 {
            return DayStats(
                points: pts,
                runs: [],
                lifts: [],
                skiMeters: 0,
                vertical: 0,
                topSpeed: 0,
                maxAlt: nil,
                skiSeconds: 0,
                startT: pts.first?.t,
                endT: pts.last?.t
            )
        }

        // 2. Hoogte gladstrijken (±20 s) en per punt de trend bepalen (over ±30 s).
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
                    if v < maxSpeed {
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
            vertical: runs.reduce(0.0) { $0 + $1.vertical },
            topSpeed: runs.reduce(0.0) { max($0, $1.topSpeed) },
            maxAlt: hs.max(),
            skiSeconds: runs.reduce(0.0) { $0 + ($1.endT - $1.startT) / 1000.0 },
            startT: pts.first?.t,
            endT: pts.last?.t
        )
    }

    public static func formatDuration(_ seconds: Double) -> String {
        let m = Int((seconds / 60.0).rounded())
        if m < 60 { return "\(m) min" }
        return "\(m / 60) u \(m % 60) min"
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

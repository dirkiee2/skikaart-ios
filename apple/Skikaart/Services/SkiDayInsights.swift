import Foundation

/// Tijd van de eerste tot de laatste GPS-meting, verdeeld over skiën, liften en de rest.
struct SkiTimeSplit: Equatable {
    let ski: Double
    let lift: Double
    /// Wachten, pauze en stukken die niet als afdaling of lift zijn herkend.
    let rest: Double
}

/// Deel van de skiafstand op één pistekleur. `colorHex` ontbreekt bij niet-herkende stukken.
struct PisteColorShare: Equatable, Identifiable {
    var id: String { label }
    let label: String
    let colorHex: String?
    let meters: Double
    let runs: Int
}

struct BestRun: Equatable, Identifiable {
    enum Kind: String { case longest, fastest, mostVertical }
    var id: String { kind.rawValue }
    let kind: Kind
    let segment: TrackSegment
}

/// Punt voor de hoogtegrafiek. Elk aaneengesloten deel met dezelfde soort krijgt een eigen `piece`.
struct ElevationSample: Equatable, Identifiable, Sendable {
    let id: Int
    let t: Double
    let altitude: Double
    let piece: Int
    let kind: TrackSegmentKind?

    var date: Date { Date(timeIntervalSince1970: t / 1000) }
}

/// Deze skidag naast het gemiddelde van de andere skidagen in hetzelfde seizoen.
struct SeasonComparison: Equatable {
    struct Row: Equatable, Identifiable {
        var id: String { label }
        let label: String
        let value: String
        let average: String
        /// Verschil met het gemiddelde in procenten.
        let change: Int
    }
    let season: String
    let otherDays: Int
    let rows: [Row]
}

enum SkiDayInsights {
    static func timeSplit(_ stats: DayStats) -> SkiTimeSplit? {
        guard stats.hasSkiActivity, let start = stats.startT, let end = stats.endT, end > start else { return nil }
        let lift = stats.lifts.reduce(0) { $0 + ($1.endT - $1.startT) / 1000 }
        return SkiTimeSplit(ski: stats.skiSeconds, lift: lift,
                            rest: max(0, (end - start) / 1000 - stats.skiSeconds - lift))
    }

    /// Verdeling van de skiafstand, grootste deel eerst en onbekend achteraan.
    static func colorShares(runs: [TrackSegment], matches: [String: TrackSegmentMatch]) -> [PisteColorShare] {
        var shares: [String: PisteColorShare] = [:]
        for run in runs {
            let match = matches[run.id].flatMap { $0.kind == "run" && $0.colorHex != nil ? $0 : nil }
            let label = match?.difficultyLabel ?? "Onbekend"
            let old = shares[label]
            shares[label] = PisteColorShare(label: label, colorHex: match?.colorHex,
                                            meters: (old?.meters ?? 0) + run.meters, runs: (old?.runs ?? 0) + 1)
        }
        return shares.values.sorted {
            if ($0.colorHex == nil) != ($1.colorHex == nil) { return $0.colorHex != nil }
            return $0.meters == $1.meters ? $0.label < $1.label : $0.meters > $1.meters
        }
    }

    /// Hele procenten die samen precies 100 zijn.
    static func percentages(_ values: [Double]) -> [Int] {
        let total = values.reduce(0, +)
        guard total > 0 else { return values.map { _ in 0 } }
        let exact = values.map { $0 / total * 100 }
        var out = exact.map { Int($0) }
        let order = exact.indices.sorted { exact[$0] - Double(out[$0]) > exact[$1] - Double(out[$1]) }
        for i in order.prefix(max(0, 100 - out.reduce(0, +))) { out[i] += 1 }
        return out
    }

    /// Pas zinvol vanaf twee afdalingen.
    static func bestRuns(_ runs: [TrackSegment]) -> [BestRun] {
        guard runs.count >= 2,
              let longest = runs.max(by: { $0.meters < $1.meters }),
              let fastest = runs.max(by: { $0.topSpeed < $1.topSpeed }),
              let deepest = runs.max(by: { $0.vertical < $1.vertical }) else { return [] }
        return [BestRun(kind: .longest, segment: longest), BestRun(kind: .mostVertical, segment: deepest),
                BestRun(kind: .fastest, segment: fastest)]
    }

    static func averageSpeed(_ run: TrackSegment) -> Double {
        let seconds = (run.endT - run.startT) / 1000
        return seconds > 0 ? run.meters / seconds : 0
    }

    /// Hoogte over de dag, per tijdvak gemiddeld zodat duizenden punten een rustige lijn worden.
    static func elevation(points: [TrackPoint], segments: [TrackSegment], maxSamples: Int = 240) -> [ElevationSample] {
        guard let first = points.first, let last = points.last, last.t > first.t else { return [] }
        var kinds = [TrackSegmentKind?](repeating: nil, count: points.count)
        for segment in segments where segment.from >= 0 && segment.to < points.count && segment.from <= segment.to {
            for i in segment.from...segment.to { kinds[i] = segment.kind }
        }
        let width = max(20_000, (last.t - first.t) / Double(max(1, maxSamples)))
        var out: [ElevationSample] = []
        var piece = 0
        var kind: TrackSegmentKind?
        var bucketStart = 0.0, previousT = 0.0, sumT = 0.0, sumAltitude = 0.0, count = 0.0

        func add(t: Double, altitude: Double) {
            out.append(ElevationSample(id: out.count, t: t, altitude: altitude, piece: piece, kind: kind))
        }
        func flush() {
            if count > 0 { add(t: sumT / count, altitude: sumAltitude / count) }
            sumT = 0; sumAltitude = 0; count = 0
        }
        for (i, point) in points.enumerated() {
            guard let altitude = point.alt, altitude.isFinite else { continue }
            if previousT > 0 {
                // Na meer dan vijf minuten zonder meting begint een nieuwe lijn.
                let gap = point.t - previousT > 300_000
                if gap || kinds[i] != kind {
                    flush()
                    piece += 1
                    kind = kinds[i]
                    if !gap, let joint = out.last { add(t: joint.t, altitude: joint.altitude) }
                } else if point.t - bucketStart >= width {
                    flush()
                }
            } else {
                kind = kinds[i]
            }
            if count == 0 { bucketStart = point.t }
            sumT += point.t; sumAltitude += altitude; count += 1
            previousT = point.t
        }
        flush()
        return out
    }

    /// Vergelijkt pas vanaf twee andere skidagen in hetzelfde seizoen.
    static func comparison(date: String, stats: DayStats, summaries: [String: TrackDaySummary]) -> SeasonComparison? {
        let season = TrackAnalyzer.seasonKey(for: date).id
        let others = summaries.values.filter {
            $0.date != date && $0.runCount > 0 && TrackAnalyzer.seasonKey(for: $0.date).id == season
        }
        guard !stats.runs.isEmpty, others.count >= 2 else { return nil }
        func row(_ label: String, _ value: Double, _ other: (TrackDaySummary) -> Double,
                 _ text: (Double) -> String) -> SeasonComparison.Row? {
            let average = others.map(other).reduce(0, +) / Double(others.count)
            guard average > 0 else { return nil }
            return .init(label: label, value: text(value), average: text(average),
                         change: Int(((value / average - 1) * 100).rounded()))
        }
        let rows = [
            row("Hoogtemeters", stats.vertical, \.vertical, PisteFormat.altitude),
            row("Skiën", stats.skiMeters, \.skiMeters, TrackAnalyzer.formatDistance),
            row("Afdalingen", Double(stats.runs.count), { Double($0.runCount) },
                { DutchDistance.number($0, decimals: $0 == $0.rounded() ? 0 : 1) }),
            row("Op de latten", stats.skiSeconds, \.durationSeconds, TrackAnalyzer.formatDuration),
        ].compactMap { $0 }
        return SeasonComparison(season: season, otherDays: others.count, rows: rows)
    }
}

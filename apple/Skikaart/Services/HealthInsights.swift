import Foundation

struct HeartSummary: Equatable {
    struct Effort: Equatable {
        let segment: TrackSegment
        let bpm: Int
    }
    let average: Int
    let highest: Int
    let highestT: Double
    let ski: Int?
    let lift: Int?
    /// De afdaling met de hoogste gemiddelde hartslag. Pas zinvol vanaf twee afdalingen met genoeg metingen.
    let hardest: Effort?
    /// Zonder training meet een Apple Watch maar af en toe.
    let isSparse: Bool
}

/// Punt voor de hartslaggrafiek. Na een lange onderbreking begint een nieuw `piece`.
struct HeartChartPoint: Equatable, Identifiable {
    let id: Int
    let t: Double
    let bpm: Double
    let piece: Int
    /// Een losse meting heeft geen lijn en krijgt een stip.
    let isAlone: Bool

    var date: Date { Date(timeIntervalSince1970: t / 1000) }
}

enum HealthInsights {
    /// Langer dan dit zonder meting: geen lijn ertussen.
    static let gap = 20.0 * 60_000

    static func summary(_ samples: [HeartSample], segments: [TrackSegment]) -> HeartSummary? {
        guard let first = samples.first, let last = samples.last, let average = Self.average(samples),
              let top = samples.max(by: { $0.high < $1.high }) else { return nil }
        func inside(_ segment: TrackSegment) -> [HeartSample] {
            samples.filter { $0.t >= segment.startT && $0.t <= segment.endT }
        }
        func pulse(_ kind: TrackSegmentKind) -> Int? {
            Self.average(segments.filter { $0.kind == kind }.flatMap(inside))
        }
        // Eén toevallige meting zegt niets over een hele afdaling.
        let efforts = segments.filter { $0.kind == .run }.compactMap { run -> HeartSummary.Effort? in
            let own = inside(run)
            guard own.count >= 3 else { return nil }
            return .init(segment: run, bpm: Int((own.map(\.bpm).reduce(0, +) / Double(own.count)).rounded()))
        }
        return HeartSummary(
            average: average, highest: Int(top.high.rounded()), highestT: top.t,
            ski: pulse(.run), lift: pulse(.lift),
            hardest: efforts.count >= 2 ? efforts.max { $0.bpm < $1.bpm } : nil,
            isSparse: samples.count < 5 || (last.t - first.t) / Double(samples.count) > 120_000
        )
    }

    /// Elk tijdvak van vijf minuten telt even zwaar. Anders weegt een training met een meting
    /// om de paar seconden zwaarder dan de rest van de dag.
    static func average(_ samples: [HeartSample]) -> Int? {
        guard !samples.isEmpty else { return nil }
        let windows = Dictionary(grouping: samples) { Int($0.t / 300_000) }.values
            .map { $0.map(\.bpm).reduce(0, +) / Double($0.count) }
        return Int((windows.reduce(0, +) / Double(windows.count)).rounded())
    }

    static func chart(_ samples: [HeartSample], maxPoints: Int = 240) -> [HeartChartPoint] {
        guard let first = samples.first, let last = samples.last else { return [] }
        let width = max(30_000, (last.t - first.t) / Double(max(1, maxPoints)))
        var pieces: [[(t: Double, bpm: Double)]] = []
        var bucket: [HeartSample] = []

        func flush() {
            guard !bucket.isEmpty else { return }
            let count = Double(bucket.count)
            pieces[pieces.count - 1].append((bucket.map(\.t).reduce(0, +) / count, bucket.map(\.bpm).reduce(0, +) / count))
            bucket = []
        }
        var previous: Double?
        for sample in samples {
            if previous.map({ sample.t - $0 > gap }) ?? true {
                flush()
                pieces.append([])
            } else if let start = bucket.first, sample.t - start.t >= width {
                flush()
            }
            bucket.append(sample)
            previous = sample.t
        }
        flush()
        var out: [HeartChartPoint] = []
        for (index, piece) in pieces.enumerated() {
            for point in piece {
                out.append(HeartChartPoint(id: out.count, t: point.t, bpm: point.bpm, piece: index, isAlone: piece.count == 1))
            }
        }
        return out
    }
}

import Foundation

/// Rekent de cijfers uit die alleen de Watch-schermen nodig hebben.
enum WatchFigures {
    /// Wie stilstaat in de rij krijgt geen nieuwe metingen. Dan is de afdaling na anderhalve minuut ook klaar.
    static func skiing(_ stats: DayStats, now: Date) -> Bool {
        guard SkiRecords.isSkiing(stats), let run = stats.runs.last else { return false }
        return now.timeIntervalSince1970 * 1000 - run.endT < 90_000
    }

    static func run(_ stats: DayStats, skiing: Bool, matches: [String: TrackSegmentMatch] = [:]) -> WatchSkiDay.Run? {
        guard let last = stats.runs.last else { return nil }
        return .init(number: stats.runs.count, meters: last.meters, vertical: Int(last.vertical.rounded()),
                     topSpeedKmh: Int((last.topSpeed * 3.6).rounded()), skiing: skiing,
                     start: Date(timeIntervalSince1970: last.startT / 1000), end: Date(timeIntervalSince1970: last.endT / 1000),
                     piste: skiing ? nil : piste(matches[last.id]))
    }

    /// Dezelfde grens als bij het automatisch afvinken van pistes.
    static func piste(_ match: TrackSegmentMatch?) -> WatchSkiDay.Run.Piste? {
        guard let match, match.kind == "run", match.confidence >= 0.45,
              let title = PisteFormat.matched(name: match.name, ref: match.ref) else { return nil }
        let difficulty = match.difficultyLabel.flatMap { ["", "Onbekend", "Overig"].contains($0) ? nil : $0.lowercased() }
        return .init(title: String(title.prefix(40)), difficulty: difficulty, colorHex: match.colorHex)
    }

    /// Kijkt alleen naar het laatste halfuur, zodat een lange skidag niet elke keer helemaal wordt doorlopen.
    static func heights(_ points: [TrackPoint], now: Date) -> WatchSkiDay.Heights? {
        typealias Heights = WatchSkiDay.Heights
        let end = now.timeIntervalSince1970
        let start = end - Heights.step * Double(Heights.slots)
        var sums = [Double](repeating: 0, count: Heights.slots)
        var counts = [Double](repeating: 0, count: Heights.slots)
        for point in points.reversed() {
            let t = point.t / 1000
            guard t >= start else { break }
            guard t <= end, let altitude = point.alt, (-500...9000).contains(altitude) else { continue }
            let slot = min(Heights.slots - 1, Int((t - start) / Heights.step))
            sums[slot] += altitude
            counts[slot] += 1
        }
        let values = zip(sums, counts).map { $1 > 0 ? Int(($0 / $1).rounded()) : nil }
        guard values.count(where: { $0 != nil }) >= 2 else { return nil }
        return .init(end: now, values: values)
    }
}

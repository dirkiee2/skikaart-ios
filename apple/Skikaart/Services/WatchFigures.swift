import Foundation

/// Rekent de cijfers uit die alleen de Watch-schermen nodig hebben.
enum WatchFigures {
    static func run(_ stats: DayStats, skiing: Bool) -> WatchSkiDay.Run? {
        guard let last = stats.runs.last else { return nil }
        return .init(number: stats.runs.count, meters: last.meters, vertical: Int(last.vertical.rounded()),
                     topSpeedKmh: Int((last.topSpeed * 3.6).rounded()), skiing: skiing)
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

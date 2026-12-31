import Foundation

/// Bepaalt wanneer de Watch trilt: één keer per afdaling, kort nadat die klaar is.
struct RunSignal {
    private var lastEnd = Date.distantPast
    private var opened = false

    mutating func rings(_ day: WatchSkiDay, now: Date) -> Bool {
        // De stand bij het openen van de app is geen nieuws.
        defer { opened = true }
        guard day.started != nil, let run = day.run, !run.skiing, let end = run.end,
              // Na een korte stop kan dezelfde afdaling nog doorgroeien.
              end.timeIntervalSince(lastEnd) > 60 else { return false }
        lastEnd = end
        return opened && now.timeIntervalSince(end) < 300
    }
}

/// Metingen van de Watch zelf, voor de gemiddelde hartslag van één afdaling.
struct PulseLog {
    private var beats: [(at: Date, bpm: Int)] = []

    mutating func add(_ bpm: Int, at date: Date) {
        if let last = beats.last, date <= last.at { return }
        beats.append((date, bpm))
        let limit = date.addingTimeInterval(-7200)
        if beats[0].at < limit { beats.removeAll { $0.at < limit } }
    }

    func average(from start: Date, to end: Date) -> Int? {
        let part = beats.filter { $0.at >= start && $0.at <= end }
        guard part.count >= 3 else { return nil }
        return Int((Double(part.reduce(0) { $0 + $1.bpm }) / Double(part.count)).rounded())
    }
}

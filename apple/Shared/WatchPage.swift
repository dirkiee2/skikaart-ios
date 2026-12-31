import Foundation

/// De schermen met cijfers, in de volgorde waarin je er met de kroon doorheen draait.
enum WatchPage: String, CaseIterable, Sendable {
    case run, today, heights, heart, family

    /// Alleen schermen waar iets op staat. Zonder opname blijven de dag en de familie over.
    static func visible(_ day: WatchSkiDay, now: Date) -> [WatchPage] {
        allCases.filter { page in
            switch page {
            case .run: day.started != nil
            case .today: true
            case .heights: day.started != nil && day.heights != nil
            case .heart: day.started != nil && day.workout == true
            case .family: day.visibleGroup(at: now) != nil || day.visibleMeeting(at: now) != nil
            }
        }
    }
}

extension WatchSkiDay {
    /// De afdaling waar je mee bezig bent, of in de lift de laatste.
    struct Run: Codable, Equatable, Sendable {
        let number: Int
        let meters: Double
        let vertical: Int
        let topSpeedKmh: Int
        let skiing: Bool
        var start: Date?
        var end: Date?
        /// Pas na de afdaling, en alleen als de app hem zeker herkent.
        var piste: Piste?

        struct Piste: Codable, Equatable, Sendable {
            let title: String
            let difficulty: String?
            let colorHex: String?
        }

        var seconds: TimeInterval? {
            guard let start, let end, end > start else { return nil }
            return end.timeIntervalSince(start)
        }

        var averageKmh: Int? { seconds.map { Int((meters / $0 * 3.6).rounded()) } }
    }

    /// Gemiddelde hoogte per tijdvak over het laatste halfuur, zonder plaatsen.
    struct Heights: Codable, Equatable, Sendable {
        struct Sample: Equatable, Identifiable, Sendable {
            let id: Int
            let date: Date
            let altitude: Int
            /// Na een lang gat in de metingen begint een nieuwe lijn.
            let piece: Int
        }

        static let step = 40.0
        static let slots = 45

        let end: Date
        let values: [Int?]

        var latest: Int? { values.last { $0 != nil } ?? nil }

        var line: [Sample] {
            var out: [Sample] = [], piece = 0
            for (index, value) in values.enumerated() {
                guard let value else { continue }
                if let previous = out.last, Double(index - previous.id) * Self.step > 300 { piece += 1 }
                let age = (Double(values.count - index) - 0.5) * Self.step
                out.append(Sample(id: index, date: end.addingTimeInterval(-age), altitude: value, piece: piece))
            }
            return out
        }
    }
}

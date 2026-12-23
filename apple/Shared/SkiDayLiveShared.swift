import ActivityKit
import Foundation

/// Gedeelde ActivityKit-attributen voor Live Activity & Dynamic Island van "Mijn skidag".
/// Wordt gecompileerd in zowel de hoofdapp (`Skikaart`) als de widget-extensie (`SkikaartWidgetExtension`).
public struct SkiDayActivityAttributes: ActivityAttributes, Sendable {
    /// Label tot de eerste GPS-meting binnen is.
    public static let waitingForGPS = "Wacht op GPS"

    public struct ContentState: Codable, Hashable, Sendable {
        public var startedAt: Date
        public var isRecording: Bool
        public var runCount: Int
        public var liftCount: Int
        public var skiMeters: Double
        public var totalMeters: Double
        public var verticalMeters: Int
        public var topSpeedKmh: Int
        public var currentSpeedKmh: Int
        public var currentAltitude: Int?
        public var lastActivityLabel: String?
        /// Tijdstip van de pauze. `startedAt` is al verschoven, zodat de teller alleen opnametijd toont.
        public var pausedAt: Date?

        public var displayMeters: Double {
            skiMeters > 0 ? skiMeters : totalMeters
        }

        public init(
            startedAt: Date,
            isRecording: Bool = true,
            runCount: Int,
            liftCount: Int,
            skiMeters: Double,
            totalMeters: Double = 0,
            verticalMeters: Int,
            topSpeedKmh: Int,
            currentSpeedKmh: Int = 0,
            currentAltitude: Int? = nil,
            lastActivityLabel: String? = nil,
            pausedAt: Date? = nil
        ) {
            self.pausedAt = pausedAt
            self.startedAt = startedAt
            self.isRecording = isRecording
            self.runCount = runCount
            self.liftCount = liftCount
            self.skiMeters = skiMeters
            self.totalMeters = totalMeters
            self.verticalMeters = verticalMeters
            self.topSpeedKmh = topSpeedKmh
            self.currentSpeedKmh = currentSpeedKmh
            self.currentAltitude = currentAltitude
            self.lastActivityLabel = lastActivityLabel
        }

        private enum CodingKeys: String, CodingKey {
            case startedAt
            case isRecording
            case runCount
            case liftCount
            case skiMeters
            case totalMeters
            case verticalMeters
            case topSpeedKmh
            case currentSpeedKmh
            case currentAltitude
            case lastActivityLabel
            case pausedAt
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            startedAt = try c.decode(Date.self, forKey: .startedAt)
            isRecording = try c.decodeIfPresent(Bool.self, forKey: .isRecording) ?? true
            runCount = try c.decode(Int.self, forKey: .runCount)
            liftCount = try c.decode(Int.self, forKey: .liftCount)
            skiMeters = try c.decode(Double.self, forKey: .skiMeters)
            totalMeters = try c.decodeIfPresent(Double.self, forKey: .totalMeters) ?? 0
            verticalMeters = try c.decode(Int.self, forKey: .verticalMeters)
            topSpeedKmh = try c.decode(Int.self, forKey: .topSpeedKmh)
            currentSpeedKmh = try c.decodeIfPresent(Int.self, forKey: .currentSpeedKmh) ?? 0
            currentAltitude = try c.decodeIfPresent(Int.self, forKey: .currentAltitude)
            lastActivityLabel = try c.decodeIfPresent(String.self, forKey: .lastActivityLabel)
            pausedAt = try c.decodeIfPresent(Date.self, forKey: .pausedAt)
        }
    }

    public var areaName: String

    public init(areaName: String) {
        self.areaName = areaName
    }
}

/// Compact dagoverzicht dat via de App Group wordt gedeeld met de Home Screen Widget.
public struct SharedSkiDaySnapshot: Codable, Sendable, Equatable {
    public var date: String
    public var areaName: String
    public var isRecording: Bool
    public var startedAt: Date?
    public var runCount: Int
    public var liftCount: Int
    public var skiMeters: Double
    public var totalMeters: Double
    public var verticalMeters: Int
    public var topSpeedKmh: Int
    public var durationSeconds: Int
    public var lastActivityLabel: String?
    public var updatedAt: Date
    public var pausedAt: Date?

    public init(
        date: String,
        areaName: String,
        isRecording: Bool,
        startedAt: Date? = nil,
        runCount: Int,
        liftCount: Int,
        skiMeters: Double,
        totalMeters: Double = 0,
        verticalMeters: Int,
        topSpeedKmh: Int,
        durationSeconds: Int = 0,
        lastActivityLabel: String? = nil,
        updatedAt: Date = Date(),
        pausedAt: Date? = nil
    ) {
        self.pausedAt = pausedAt
        self.date = date
        self.areaName = areaName
        self.isRecording = isRecording
        self.startedAt = startedAt
        self.runCount = runCount
        self.liftCount = liftCount
        self.skiMeters = skiMeters
        self.totalMeters = totalMeters
        self.verticalMeters = verticalMeters
        self.topSpeedKmh = topSpeedKmh
        self.durationSeconds = durationSeconds
        self.lastActivityLabel = lastActivityLabel
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case date
        case areaName
        case isRecording
        case startedAt
        case runCount
        case liftCount
        case skiMeters
        case totalMeters
        case verticalMeters
        case topSpeedKmh
        case durationSeconds
        case lastActivityLabel
        case updatedAt
        case pausedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        areaName = try c.decode(String.self, forKey: .areaName)
        isRecording = try c.decode(Bool.self, forKey: .isRecording)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        runCount = try c.decode(Int.self, forKey: .runCount)
        liftCount = try c.decode(Int.self, forKey: .liftCount)
        skiMeters = try c.decode(Double.self, forKey: .skiMeters)
        totalMeters = try c.decodeIfPresent(Double.self, forKey: .totalMeters) ?? 0
        verticalMeters = try c.decode(Int.self, forKey: .verticalMeters)
        topSpeedKmh = try c.decode(Int.self, forKey: .topSpeedKmh)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
        lastActivityLabel = try c.decodeIfPresent(String.self, forKey: .lastActivityLabel)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        pausedAt = try c.decodeIfPresent(Date.self, forKey: .pausedAt)
    }

    public var displayMeters: Double {
        skiMeters > 0 ? skiMeters : totalMeters
    }

    /// Alleen bruikbaar op de dag zelf: de cijfers van gisteren horen niet op de widget.
    public func today(at now: Date = Date()) -> Self? {
        Calendar.current.isDate(updatedAt, inSameDayAs: now) ? self : nil
    }

    public var formattedDistance: String {
        DutchDistance.text(displayMeters)
    }
}

/// Leest en schrijft de gedeelde skidag-momentopname in de App Group (`group.nl.skikaart.app`).
public enum SkiDaySharedStore {
    public static let appGroupID = "group.nl.skikaart.app"
    private static let snapshotKey = "skikaart.sharedSkiDaySnapshot"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static func save(_ snapshot: SharedSkiDaySnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    public static func load() -> SharedSkiDaySnapshot? {
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(SharedSkiDaySnapshot.self, from: data)
    }
}

import ActivityKit
import Foundation

/// Gedeelde ActivityKit-attributen voor Live Activity & Dynamic Island van "Mijn skidag".
/// Wordt gecompileerd in zowel de hoofdapp (`Skikaart`) als de widget-extensie (`SkikaartWidgetExtension`).
public struct SkiDayActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var startedAt: Date
        public var runCount: Int
        public var liftCount: Int
        public var skiMeters: Double
        public var verticalMeters: Int
        public var topSpeedKmh: Int
        public var currentAltitude: Int?
        public var lastActivityLabel: String?

        public init(
            startedAt: Date,
            runCount: Int,
            liftCount: Int,
            skiMeters: Double,
            verticalMeters: Int,
            topSpeedKmh: Int,
            currentAltitude: Int? = nil,
            lastActivityLabel: String? = nil
        ) {
            self.startedAt = startedAt
            self.runCount = runCount
            self.liftCount = liftCount
            self.skiMeters = skiMeters
            self.verticalMeters = verticalMeters
            self.topSpeedKmh = topSpeedKmh
            self.currentAltitude = currentAltitude
            self.lastActivityLabel = lastActivityLabel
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
    public var verticalMeters: Int
    public var topSpeedKmh: Int
    public var lastActivityLabel: String?
    public var updatedAt: Date

    public init(
        date: String,
        areaName: String,
        isRecording: Bool,
        startedAt: Date? = nil,
        runCount: Int,
        liftCount: Int,
        skiMeters: Double,
        verticalMeters: Int,
        topSpeedKmh: Int,
        lastActivityLabel: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.date = date
        self.areaName = areaName
        self.isRecording = isRecording
        self.startedAt = startedAt
        self.runCount = runCount
        self.liftCount = liftCount
        self.skiMeters = skiMeters
        self.verticalMeters = verticalMeters
        self.topSpeedKmh = topSpeedKmh
        self.lastActivityLabel = lastActivityLabel
        self.updatedAt = updatedAt
    }

    public var formattedDistance: String {
        if skiMeters >= 1000 {
            return String(format: "%.1f km", skiMeters / 1000.0)
        }
        return "\(Int(skiMeters.rounded())) m"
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

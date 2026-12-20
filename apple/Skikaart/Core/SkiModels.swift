import Foundation

public enum RunConvention: String, Codable, Sendable, Equatable {
    case europe = "e"
    case northAmerica = "n"
    case japan = "j"
}

public enum MaxDifficulty: String, Codable, Sendable, Equatable, CaseIterable {
    case easy = "easy"
    case easyStrict = "easy-strict"
    case intermediate = "intermediate"
    case all = "all"
}

public struct SkiArea: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let n: String
    public let c: String
    public let r: String
    public let l: [String]
    public let p: [Double]
    public let b: [Double]
    public let rc: RunConvention
    public let km: Double
    public let runs: [String: [Double]]
    public let lifts: Int
    public let lt: [String: Int]
    public let top: Double?
    public let bot: Double?
    public let w: String?
}

public struct MergedSkiGeoJSON: Codable, Sendable, Equatable {
    public let runs: String
    public let lifts: String
    public let stations: String
}

public struct NearestAreaMatch: Codable, Sendable, Equatable {
    public let area: SkiArea
    public let km: Double
    public let inside: Bool
}

public struct CompositionSegment: Codable, Sendable, Equatable {
    public let key: String
    public let color: String
    public let label: String
    public let km: Double
}

public struct AreaLoadSummary: Codable, Sendable, Equatable {
    public let areaId: String
    public let runCount: Int
    public let liftCount: Int
    public let stationCount: Int
}

public struct RunProps: Codable, Sendable, Equatable {
    public let kind: String
    public let id: String
    public let group: String
    public let pisteType: String
    public let difficulty: String
    public let name: String
    public let ref: String
    public let label: String
    public let isArea: Bool
    public let groomed: String
    public let lit: Bool
    public let outside: Bool?
    public let area: String?
    public let selKey: String?
    public let color: String?
}

public struct LiftProps: Codable, Sendable, Equatable {
    public let kind: String
    public let id: String
    public let liftType: String
    public let name: String
    public let ref: String
    public let label: String
    public let occupancy: Int?
    public let capacity: Int?
    /// Ritduur in minuten (conform `shared/types.ts`).
    public let duration: Double?
    public let heating: Bool
    public let bubble: Bool
    public let detachable: Bool
    public let outside: Bool?
    public let area: String?
    public let selKey: String?

    /// Afgeronde ritduur in minuten (minimaal 1 min wanneer ingesteld en > 0).
    public var durationMinutes: Int? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return max(1, Int(duration.rounded()))
    }
}

public struct RunSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let props: RunProps
    public let length: Double
    public let midpoint: [Double]
    public let color: String
    public let colorHex: String
    public let shape: String
    public let difficultyLabel: String
    public let kindLabel: String
}

public struct LiftSummary: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let props: LiftProps
    public let midpoint: [Double]
    public let typeLabel: String
}

public struct ProfileSeries: Codable, Sendable, Equatable {
    public let points: [[Double]]
    public let distances: [Double]
    public let heights: [Double]
    public let gradients: [Double]
    public let breaks: [Int]
}

public struct ProfileStats: Codable, Sendable, Equatable {
    public let length: Double
    public let top: Double
    public let bottom: Double
    public let vertical: Double
    public let avgGradient: Double
    public let maxGradient: Double
    public let start: Double
    public let end: Double
    public let steepShare: Double
    public let series: ProfileSeries
}

public struct RouteEndpoint: Codable, Sendable, Equatable {
    /// Een gedeelde familiepositie is een momentopname en mag niet in een deellink.
    var familyMeasurement: Date? = nil
    public let label: String
    public let lon: Double
    public let lat: Double

    public init(label: String, lon: Double, lat: Double) {
        self.label = label
        self.lon = lon
        self.lat = lat
    }
}

public struct RouteStep: Codable, Sendable, Equatable {
    public let kind: String
    public let run: RunProps?
    public let lift: LiftProps?
    public let meters: Double
    public let seconds: Double
    public let down: Bool?
    public let coords: [[[Double]]]?
}

public struct RouteLine: Codable, Sendable, Equatable {
    public let kind: String
    public let coords: [[Double]]
    public let difficulty: String?
}

public struct RouteResult: Codable, Sendable, Equatable {
    public let steps: [RouteStep]
    public let seconds: Double
    public let lines: [RouteLine]
}

public struct RouteLeg: Codable, Sendable, Equatable {
    public let kind: String
    public let lift: LiftProps?
    public let runs: [RunProps]?
    public let seconds: Double
    public let meters: Double
    public let down: Bool?
    public let hardest: String?
    public let coords: [[[Double]]]?
}

public struct RoutePlanOutcome: Codable, Sendable, Equatable {
    public let ok: Bool
    public let error: String?
    public let result: RouteResult?
    public let legs: [RouteLeg]?
}

public struct Poi: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let kind: String
    public let lon: Double
    public let lat: Double
    public let ele: Int?
    public let onSlope: Bool?
    public let near: String?
}

public struct PoiTilePlan: Codable, Sendable, Equatable {
    public let tiles: [[Int]]
    public let truncated: Bool
}

public struct DifficultyStyleInfo: Codable, Sendable, Equatable {
    public let color: String
    public let shape: String
    public let label: String
    public let hex: String
}

public struct SharedCoord: Codable, Sendable, Equatable {
    public let lon: Double
    public let lat: Double
    public let name: String

    public init(lon: Double, lat: Double, name: String) {
        self.lon = lon
        self.lat = lat
        self.name = name
    }
}

public struct SharedPayload: Codable, Sendable, Equatable {
    public let kind: String
    public let lon: Double?
    public let lat: Double?
    public let name: String?
    public let area: String?
    public let time: String?
    public let from: SharedCoord?
    public let to: SharedCoord?
    public let max: MaxDifficulty?

    public init(
        kind: String,
        lon: Double? = nil,
        lat: Double? = nil,
        name: String? = nil,
        area: String? = nil,
        time: String? = nil,
        from: SharedCoord? = nil,
        to: SharedCoord? = nil,
        max: MaxDifficulty? = nil
    ) {
        self.kind = kind
        self.lon = lon
        self.lat = lat
        self.name = name
        self.area = area
        self.time = time
        self.from = from
        self.to = to
        self.max = max
    }
}

public struct FlightKey: Codable, Sendable, Equatable {
    public let dist: Double
    public let cam: [Double]
    public let camAlt: Double
    public let target: [Double]
    public let targetAlt: Double
    public let ahead: Double
}

public struct RunMeta: Codable, Sendable, Equatable {
    public let featureCount: Int
    public let bounds: [Double]?
}

public struct SteepRunSegment: Codable, Sendable, Equatable {
    public let seg: Int
    public let c: Int
    public let i: Int
    public let j: Int
}

public struct RouteMapGeoJSON: Codable, Sendable, Equatable {
    public let lines: String
    public let points: String
}

public struct RoutePrefs: Codable, Sendable, Equatable {
    public let max: MaxDifficulty
}

public struct OfflineRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { areaId }
    public let areaId: String
    public let name: String
    public let packId: String
    public let savedAt: Double
    public let bytes: Int64
    public let complete: Bool
    public let placesOk: Bool?
    public let demTotal: Int?
    public let demFailed: Int?
    public let pendingPackId: String?

    public var slopesMissing: Bool? = nil

    public var issues: [String] {
        guard complete else { return [] }
        var out: [String] = []
        if slopesMissing == true { out.append("pistes en liften") }
        if placesOk == false {
            out.append("plekken")
        }
        let failed = demFailed ?? 0
        if failed > 0 {
            if let total = demTotal {
                out.append("hoogtes (\(failed) van \(total) tegels)")
            } else {
                out.append("hoogtes")
            }
        }
        return out
    }

    public var isFull: Bool {
        complete && issues.isEmpty
    }

    public var isPartial: Bool {
        complete && !issues.isEmpty
    }
}

public struct TrackSegmentInputPayload: Encodable, Sendable {
    public let id: String
    public let kind: String
    public let coords: [[Double]]

    public init(id: String, kind: String, coords: [[Double]]) {
        self.id = id
        self.kind = kind
        self.coords = coords
    }
}

public struct TrackSegmentMatch: Codable, Sendable, Equatable {
    public let segmentId: String
    public let kind: String
    public let key: String
    public let name: String
    public let ref: String
    public let colorHex: String?
    public let shape: String?
    public let difficultyLabel: String?
    public let liftType: String?
    public let typeLabel: String?
    public let confidence: Double
    public let midpoint: [Double]
    public let bounds: [Double]?
}


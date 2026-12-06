import Foundation

/// Eenvoudige `Sendable` kaartcoördinaat voor snapshots van locatie en kaartmidden.
public struct GeoCoordinate: Sendable, Equatable, Codable {
    public let lon: Double
    public let lat: Double

    public init(lon: Double, lat: Double) {
        self.lon = lon
        self.lat = lat
    }
}

/// Rechtstreekse, eenduidige vraag-intentie (voor snelle chips en directe lokale afhandeling in <50 ms).
public enum MountainDirectIntent: String, Sendable, Equatable, CaseIterable {
    case unskiedRuns
    case nearbyFood
    case routeToValley
    case weatherNow
    case fastestSkiDay
    case bestSkiDay
    case seasonOverview
    case blueRuns
    case redRuns
    case blackRuns
    case viewpoints
}

/// Contextuele snelle chip bovenaan het Zoeken-tabblad (zonder typen bruikbaar met handschoenen).
public struct MountainQuickChip: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let query: String
    public let intent: MountainDirectIntent

    public init(
        id: String,
        title: String,
        systemImage: String,
        query: String,
        intent: MountainDirectIntent
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.query = query
        self.intent = intent
    }
}

/// Vervolg-chip onderaan een gegenereerd resultaat om met één tik te verfijnen.
public struct SkiGenUISuggestion: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let query: String
    public let directIntent: MountainDirectIntent?

    public init(
        id: String,
        title: String,
        systemImage: String,
        query: String,
        directIntent: MountainDirectIntent? = nil
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.query = query
        self.directIntent = directIntent
    }
}

/// Melding wanneer een startpunt is teruggevallen op het kaartmidden/hoofdpunt (buiten GPS-gebied).
public struct MountainOriginNotice: Sendable, Equatable {
    public let message: String
    public let adjustTarget: RouteEndpoint?
    public let adjustDifficulty: MaxDifficulty

    public init(
        message: String,
        adjustTarget: RouteEndpoint? = nil,
        adjustDifficulty: MaxDifficulty = .all
    ) {
        self.message = message
        self.adjustTarget = adjustTarget
        self.adjustDifficulty = adjustDifficulty
    }
}

/// Berekende vertrekpositie voor nabijheid en routes binnen het geopende skigebied.
public struct MountainOriginResolution: Sendable, Equatable {
    public let endpoint: RouteEndpoint
    public let isUserGPSInArea: Bool
    public let fallbackNote: String?

    public init(endpoint: RouteEndpoint, isUserGPSInArea: Bool, fallbackNote: String?) {
        self.endpoint = endpoint
        self.isUserGPSInArea = isUserGPSInArea
        self.fallbackNote = fallbackNote
    }
}

/// Plek met optionele hemelsbrede afstand vanaf de huidige vertrekpositie.
public struct PlaceDistanceItem: Identifiable, Sendable, Equatable {
    public var id: String { poi.id }
    public let poi: Poi
    public let distanceMeters: Double?

    public init(poi: Poi, distanceMeters: Double? = nil) {
        self.poi = poi
        self.distanceMeters = distanceMeters
    }
}

/// Samenvatting van één uitgelichte skidag (bijv. snelste afdaling, beste dag of vergelijking).
public struct SkiDayHighlightItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let date: String
    public let title: String
    public let subtitle: String
    public let badge: String?
    public let summary: TrackDaySummary

    public init(
        id: String,
        date: String,
        title: String,
        subtitle: String,
        badge: String? = nil,
        summary: TrackDaySummary
    ) {
        self.id = id
        self.date = date
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.summary = summary
    }
}

/// Acties die direct vanuit een gegenereerde UI-kaart op `AppModel` kunnen worden uitgevoerd.
public enum SkiGenUIAction: Sendable, Equatable {
    case openRun(RunSummary)
    case openLift(LiftSummary)
    case openPoi(Poi)
    case startRoute(from: RouteEndpoint, to: RouteEndpoint, max: MaxDifficulty)
    case adjustRouteStart(to: RouteEndpoint?, max: MaxDifficulty)
    case openWeather
    case openSkiDay(date: String)
    case openTrackTab
    case openArea(SkiArea)
    case askFollowUp(query: String, directIntent: MountainDirectIntent?)
}

/// Vaste, declaratieve catalogus van native SwiftUI-bouwstenen (herbruikbaar voor Zoeken en later "Nu op de berg").
public enum SkiGenUIBlock: Identifiable, Sendable, Equatable {
    case summary(
        id: String,
        headline: String,
        detail: String?,
        originNotice: MountainOriginNotice?
    )
    case runList(
        id: String,
        title: String,
        runs: [RunSummary],
        skiedKeys: Set<String>,
        totalMatchingCount: Int
    )
    case liftList(
        id: String,
        title: String,
        lifts: [LiftSummary],
        totalMatchingCount: Int
    )
    case placeList(
        id: String,
        title: String,
        places: [PlaceDistanceItem],
        showRouteButton: Bool,
        routeDifficulty: MaxDifficulty
    )
    case routeAction(
        id: String,
        title: String,
        from: RouteEndpoint,
        to: RouteEndpoint,
        maxDifficulty: MaxDifficulty,
        outcome: RoutePlanOutcome,
        originNotice: MountainOriginNotice?
    )
    case weather(
        id: String,
        areaName: String,
        snapshot: WeatherSnapshot,
        focusNote: String?
    )
    case skiDayHighlights(
        id: String,
        title: String,
        items: [SkiDayHighlightItem]
    )
    case seasonSummary(
        id: String,
        title: String,
        seasons: [SkiSeasonSummary],
        averageDayMeters: Double?,
        averageDayVertical: Double?,
        averageDayRuns: Double?
    )
    case areaList(
        id: String,
        title: String,
        areas: [SkiArea]
    )

    public var id: String {
        switch self {
        case .summary(let id, _, _, _): return id
        case .runList(let id, _, _, _, _): return id
        case .liftList(let id, _, _, _): return id
        case .placeList(let id, _, _, _, _): return id
        case .routeAction(let id, _, _, _, _, _, _): return id
        case .weather(let id, _, _, _): return id
        case .skiDayHighlights(let id, _, _): return id
        case .seasonSummary(let id, _, _, _, _, _): return id
        case .areaList(let id, _, _): return id
        }
    }
}

/// Interne bron-aanduiding voor tests en diagnostiek (wordt niet zichtbaar getoond in de gebruikersinterface).
public enum MountainEngineSource: String, Sendable, Equatable {
    case localDeterministic
    case foundationModels
}

/// Volledige uitvoer van één "Vraag de berg"-aanvraag, klaar voor de native SwiftUI-renderer.
public struct SkiGenUICanvas: Sendable, Equatable {
    public let query: String
    public let blocks: [SkiGenUIBlock]
    public let followUps: [SkiGenUISuggestion]
    public let isStreaming: Bool
    public let engineSource: MountainEngineSource

    public init(
        query: String,
        blocks: [SkiGenUIBlock],
        followUps: [SkiGenUISuggestion] = [],
        isStreaming: Bool = false,
        engineSource: MountainEngineSource = .localDeterministic
    ) {
        self.query = query
        self.blocks = blocks
        self.followUps = followUps
        self.isStreaming = isStreaming
        self.engineSource = engineSource
    }
}

/// Onveranderlijke `Sendable` momentopname van alle relevante Skikaart-gegevens voor één vraag.
public struct MountainQuestionContext: Sendable {
    public let activeArea: SkiArea?
    public let runs: [RunSummary]
    public let lifts: [LiftSummary]
    public let pois: [Poi]
    public let skiedRunKeys: Set<String>
    public let activeWeather: WeatherSnapshot?
    public let userCoordinate: GeoCoordinate?
    public let mapCenter: GeoCoordinate?
    public let daySummaries: [TrackDaySummary]
    public let areaNamesById: [String: String]
    public let suggestedAreas: [SkiArea]
    public let now: Date

    public init(
        activeArea: SkiArea?,
        runs: [RunSummary],
        lifts: [LiftSummary],
        pois: [Poi],
        skiedRunKeys: Set<String>,
        activeWeather: WeatherSnapshot?,
        userCoordinate: GeoCoordinate?,
        mapCenter: GeoCoordinate?,
        daySummaries: [TrackDaySummary],
        areaNamesById: [String: String],
        suggestedAreas: [SkiArea],
        now: Date = Date()
    ) {
        self.activeArea = activeArea
        self.runs = runs
        self.lifts = lifts
        self.pois = pois
        self.skiedRunKeys = skiedRunKeys
        self.activeWeather = activeWeather
        self.userCoordinate = userCoordinate
        self.mapCenter = mapCenter
        self.daySummaries = daySummaries
        self.areaNamesById = areaNamesById
        self.suggestedAreas = suggestedAreas
        self.now = now
    }
}

/// Async routeplanner-functie die `SkiCore.planRoute` (of een mock in unit tests) aanroept.
public typealias MountainRoutePlanner = @Sendable (RouteEndpoint, RouteEndpoint, MaxDifficulty) async -> RoutePlanOutcome?

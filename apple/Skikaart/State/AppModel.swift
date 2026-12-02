import CoreLocation
import Foundation
import Observation
import SwiftUI

public enum SheetDetentKind: Hashable, Sendable {
    case peek
    case medium
    case large

    var presentationDetent: PresentationDetent {
        switch self {
        case .peek: return .height(152)
        case .medium: return .medium
        case .large: return .large
        }
    }

    /// Geschatte hoogte van het paneel onderaan voor kaartpadding en attributiepositie.
    func estimatedBottomInset(screenHeight: CGFloat) -> CGFloat {
        switch self {
        case .peek: return 164
        case .medium: return max(320, screenHeight * 0.48)
        case .large: return max(320, screenHeight * 0.48)
        }
    }
}

public enum AreaTab: String, CaseIterable, Identifiable, Sendable {
    case runs = "Pistes"
    case lifts = "Liften"
    case places = "Plekken"

    public var id: String { rawValue }
}

public enum SheetRoute: Hashable, Sendable {
    case run(key: String)
    case lift(id: String)
    case poi(id: String)
    case route
    case offline
    case track
    case family(inviteCode: String?)
}

public struct NearbyAreaEntry: Identifiable, Sendable, Equatable {
    public var id: String { area.id }
    public let area: SkiArea
    public let km: Double
}

public struct SearchResults: Sendable, Equatable {
    public var runs: [RunSummary] = []
    public var lifts: [LiftSummary] = []
    public var places: [Poi] = []
    public var areas: [SkiArea] = []

    public var isEmpty: Bool {
        runs.isEmpty && lifts.isEmpty && places.isEmpty && areas.isEmpty
    }
}

public enum RouteField: Hashable, Sendable {
    case from
    case to
}

public struct RouteDraft: Sendable, Equatable {
    public var from: RouteEndpoint?
    public var to: RouteEndpoint?
    public var max: MaxDifficulty = .all
    public var picking: RouteField?
    public var mapPickActive = false
    public var isCalculating = false
    public var outcome: RoutePlanOutcome?
    public var activeLegIndex: Int?
    public var errorMessage: String?
}

public struct WhereAmIResult: Sendable, Equatable {
    public let text: String
    public let shareURL: String
    public let lon: Double
    public let lat: Double
}

/// Centrale appstatus (vervangt `src/state.tsx`). Draait op `@MainActor` met zwaar rekenwerk in `SkiCore`.
@MainActor
@Observable
public final class AppModel {
    public let location = LocationService()
    public let dem = DEMStore()
    public let offline = OfflineStore()
    public let track = TrackRecorder()
    public let family = FamilyModel()
    private let files = FileStore.shared
    private let areaStore = AreaStore()
    private let placeStore = PlaceStore()
    public private(set) var core: SkiCore?

    // Kaartstijl & bronnen
    public var mapStyleJSON: String = ""
    public var mapStyleRevision: Int = 0
    public var mapSources = MapSourcesSnapshot()
    public var cameraCommand: CameraCommand?
    private var nextCameraId = 1

    // Gebiedenindex & actief gebied
    public private(set) var areas: [SkiArea] = []
    public private(set) var biggestAreas: [SkiArea] = []
    public private(set) var nearbyToUserAreas: [NearbyAreaEntry] = []
    public private(set) var activeArea: SkiArea?
    public private(set) var activeAreaPlaceText: String = ""
    public private(set) var activeComposition: [CompositionSegment] = []
    public private(set) var nearbyAreas: [SkiArea] = []
    public private(set) var runs: [RunSummary] = []
    public private(set) var lifts: [LiftSummary] = []
    public private(set) var pois: [Poi] = []

    // UI-staat
    public var areaTab: AreaTab = .runs
    public var colorFilterHex: String?
    public var selectedKey: String?
    public var sheetDetent: PresentationDetent = .medium
    public var navPath: [SheetRoute] = []
    public var active3D: Run3DPresentation?

    // Routeplanner & "Waar ben ik?"
    public var routeDraft = RouteDraft()
    public var whereAmIResult: WhereAmIResult?
    public var isLocatingWhereAmI = false
    public var whereAmIError: String?

    // Zoeken
    public var isSearchActive = false
    public var searchQuery = ""
    public var searchResults = SearchResults()
    private var preSearchDetent: PresentationDetent = .medium

    // Statusmeldingen
    public var isBootstrapping = true
    public var isLoadingArea = false
    public var errorMessage: String?
    public var statusBanner: String?

    private var currentConvention: RunConvention = .europe
    private var activeLoadTask: Task<Void, Never>?
    private var placesTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?

    public var detentKind: SheetDetentKind {
        if sheetDetent == .large { return .large }
        if sheetDetent == .medium { return .medium }
        return .peek
    }

    public func bootstrap(initialTarget: String?) async {
        do {
            let skiCore = try SkiCore()
            self.core = skiCore
            self.mapStyleJSON = try await skiCore.fullNativeMapStyleJSON(convention: .europe)
            self.mapStyleRevision += 1

            track.onRecordedPoint = { [weak self] point in
                self?.family.handleTrackedPoint(point)
            }
            await offline.loadRecords()
            await track.loadInitialState()
            await family.loadInitialState()
            syncFamilyOverlay()
            if let prefs: RoutePrefs = await files.readJSON("route-prefs.json", as: RoutePrefs.self) {
                routeDraft.max = prefs.max
            }

            let index = try await areaStore.loadIndex()
            self.areas = index.areas
            self.biggestAreas = Array(index.areas.sorted { $0.km > $1.km }.prefix(15))
            _ = try await skiCore.loadAreas(json: index.areasJSON)
            await refreshWorldAreasSource()

            self.isBootstrapping = false
            self.errorMessage = nil

            if let initialTarget, !initialTarget.isEmpty {
                await handleDeepLink(initialTarget)
            }
        } catch {
            self.isBootstrapping = false
            self.errorMessage = "Kon skigebieden niet laden: \(error.localizedDescription)"
        }
    }

    // MARK: - Gebied openen & sluiten

    public func openArea(_ area: SkiArea, snapTo detent: PresentationDetent = .medium, animated: Bool = true) {
        activeLoadTask?.cancel()
        placesTask?.cancel()

        let previousId = activeArea?.id
        activeArea = area
        colorFilterHex = nil
        selectedKey = nil
        statusBanner = nil
        errorMessage = nil
        areaTab = .runs
        isSearchActive = false
        searchQuery = ""
        isLoadingArea = true
        sheetDetent = detent
        navPath = []

        issueCamera(.fitBounds(area.b, animated: animated))

        activeLoadTask = Task { [weak self] in
            guard let self, let core = self.core else { return }
            do {
                if self.currentConvention != area.rc {
                    self.currentConvention = area.rc
                    self.mapStyleJSON = try await core.fullNativeMapStyleJSON(convention: area.rc)
                    self.mapStyleRevision += 1
                }

                let place = try await core.areaPlace(area: area)
                let comp = try await core.composition(area: area)
                let nearAll = try await core.nearbyAreas(areaId: area.id, limit: 6, maxKm: 25)
                let mergeNeighbors = nearAll.filter { $0.km >= 3 }.prefix(4)

                // Hoofdgebied laden (cache-first bij offline)
                let primaryLoaded = try await self.areaStore.loadAreaData(areaId: area.id)
                let shapeJSON = await self.areaStore.loadAreaShapeJSON(areaId: area.id)

                if Task.isCancelled { return }

                // Buurgebieden binnen 15 km parallel bijladen voor doorlopende kaart
                var entryFragments: [String] = []
                let encoder = JSONEncoder()
                if let primaryAreaBytes = try? encoder.encode(area),
                   let primaryAreaStr = String(data: primaryAreaBytes, encoding: .utf8) {
                    entryFragments.append("{\"area\":\(primaryAreaStr),\"data\":\(primaryLoaded.dataJSON)}")
                }
                for nb in mergeNeighbors {
                    if let nbLoaded = try? await self.areaStore.loadAreaData(areaId: nb.id),
                       let nbBytes = try? encoder.encode(nb),
                       let nbStr = String(data: nbBytes, encoding: .utf8) {
                        entryFragments.append("{\"area\":\(nbStr),\"data\":\(nbLoaded.dataJSON)}")
                    }
                }

                if Task.isCancelled { return }

                let entriesJSON = "[\(entryFragments.joined(separator: ","))]"
                _ = try await core.loadMergedAreas(
                    entriesJson: entriesJSON,
                    primaryAreaId: area.id,
                    primaryShapeJson: shapeJSON,
                    convention: area.rc
                )

                let loadedRuns = try await core.listedRuns()
                let loadedLifts = try await core.listedLifts()
                let runsJSON = try await core.runsGeoJSON()
                let liftsJSON = try await core.liftsGeoJSON()
                let stationsJSON = try await core.stationsGeoJSON()

                if Task.isCancelled { return }

                self.activeAreaPlaceText = place
                self.activeComposition = comp
                self.nearbyAreas = nearAll
                self.runs = loadedRuns
                self.lifts = loadedLifts
                self.statusBanner = primaryLoaded.fromCache ? "Geen verbinding: dit zijn de bewaarde gegevens op je toestel." : nil
                self.isLoadingArea = false

                self.mapSources.runsJSON = runsJSON
                self.mapSources.liftsJSON = liftsJSON
                self.mapSources.stationsJSON = stationsJSON
                self.mapSources.areaRev += 1

                if previousId != area.id {
                    self.pois = []
                    self.mapSources.placesJSON = MapSourcesSnapshot.emptyGeoJSON
                    self.mapSources.placesRev += 1
                    await self.refreshWorldAreasSource()
                }

                self.placesTask = Task { [weak self] in
                    guard let self, let core = self.core else { return }
                    let foundPois = await self.placeStore.loadPlaces(area: area, core: core)
                    if Task.isCancelled || self.activeArea?.id != area.id { return }
                    self.pois = foundPois
                    if let geo = try? await core.placesGeoJSON(foundPois) {
                        self.mapSources.placesJSON = geo
                        self.mapSources.placesRev += 1
                    }
                }
            } catch {
                if Task.isCancelled { return }
                self.isLoadingArea = false
                self.errorMessage = "Kon dit skigebied niet laden."
            }
        }
    }

    public func closeArea() {
        activeLoadTask?.cancel()
        placesTask?.cancel()
        activeArea = nil
        activeAreaPlaceText = ""
        activeComposition = []
        nearbyAreas = []
        runs = []
        lifts = []
        pois = []
        colorFilterHex = nil
        selectedKey = nil
        statusBanner = nil
        isLoadingArea = false
        navPath = []
        sheetDetent = .medium

        mapSources.runsJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.liftsJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.stationsJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.areaRev += 1
        mapSources.placesJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.placesRev += 1

        Task {
            try? await core?.clearLoadedArea()
            await refreshWorldAreasSource()
        }
    }

    public func recenterOnActiveArea() {
        guard let area = activeArea else { return }
        issueCamera(.fitBounds(area.b, animated: true))
    }

    // MARK: - Zoeken

    public func openSearch() {
        if !isSearchActive {
            preSearchDetent = sheetDetent
            isSearchActive = true
        }
        sheetDetent = .large
        updateSearch(query: searchQuery)
    }

    public func closeSearch() {
        isSearchActive = false
        searchQuery = ""
        searchResults = SearchResults()
        sheetDetent = preSearchDetent
    }

    public func updateSearch(query: String) {
        searchQuery = query
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = SearchResults()
            return
        }
        searchTask = Task { [weak self] in
            guard let self, let core = self.core else { return }
            let inArea = self.activeArea != nil
            let matchingRuns = inArea ? ((try? await core.filterRuns(query: trimmed)) ?? []) : []
            let matchingLifts = inArea ? ((try? await core.filterLifts(query: trimmed)) ?? []) : []
            let matchingPlaces = inArea
                ? ((try? await core.searchPois(self.pois, query: trimmed, limit: 20)) ?? [])
                : []
            let matchingAreas = (try? await core.searchAreas(query: trimmed, limit: inArea ? 6 : 20)) ?? []
            if Task.isCancelled { return }
            self.searchResults = SearchResults(
                runs: Array(matchingRuns.prefix(25)),
                lifts: Array(matchingLifts.prefix(20)),
                places: matchingPlaces,
                areas: matchingAreas
            )
        }
    }

    // MARK: - Kleurfilter, selectie & navigatie

    public var filteredRuns: [RunSummary] {
        guard let hex = colorFilterHex else { return runs }
        return runs.filter { $0.colorHex == hex }
    }

    public func toggleColorFilter(_ hex: String) {
        colorFilterHex = (colorFilterHex == hex) ? nil : hex
    }

    public func selectRun(_ run: RunSummary) {
        isSearchActive = false
        searchQuery = ""
        selectedKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
        if run.midpoint.count >= 2 {
            issueCamera(.flyTo(lon: run.midpoint[0], lat: run.midpoint[1], zoom: 14.2, animated: true))
        }
        sheetDetent = .medium
        navPath = [.run(key: run.key)]
    }

    public func selectLift(_ lift: LiftSummary) {
        isSearchActive = false
        searchQuery = ""
        selectedKey = lift.props.selKey ?? activeArea.map { "\($0.id)|\(lift.id)" } ?? lift.id
        if lift.midpoint.count >= 2 {
            issueCamera(.flyTo(lon: lift.midpoint[0], lat: lift.midpoint[1], zoom: 14.2, animated: true))
        }
        sheetDetent = .medium
        navPath = [.lift(id: lift.id)]
    }

    public func selectPoi(_ poi: Poi) {
        isSearchActive = false
        searchQuery = ""
        selectedKey = nil
        issueCamera(.flyTo(lon: poi.lon, lat: poi.lat, zoom: 15.0, animated: true))
        sheetDetent = .medium
        navPath = [.poi(id: poi.id)]
    }

    public func fitBounds(_ bbox: [Double], animated: Bool = true) {
        issueCamera(.fitBounds(bbox, animated: animated))
    }

    public func flyTo(lon: Double, lat: Double, zoom: Double, animated: Bool = true) {
        issueCamera(.flyTo(lon: lon, lat: lat, zoom: zoom, animated: animated))
    }

    public func setProfileCursor(lon: Double, lat: Double) {
        let json = """
        {"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"Point","coordinates":[\(lon),\(lat)]},"properties":{}}]}
        """
        mapSources.cursorJSON = json
        mapSources.cursorRev += 1
    }

    public func clearProfileCursor() {
        guard mapSources.cursorJSON != MapSourcesSnapshot.emptyGeoJSON else { return }
        mapSources.cursorJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.cursorRev += 1
    }

    // MARK: - Routeplanner

    public func openRoute(to: RouteEndpoint? = nil, from: RouteEndpoint? = nil) {
        isSearchActive = false
        selectedKey = nil
        clearProfileCursor()
        if let from {
            routeDraft.from = from
        } else if routeDraft.from == nil, let coord = location.lastCoordinate {
            routeDraft.from = RouteEndpoint(label: "Mijn locatie", lon: coord.longitude, lat: coord.latitude)
        }
        if let to {
            routeDraft.to = to
        }
        routeDraft.picking = (routeDraft.from == nil) ? .from : (routeDraft.to == nil ? .to : nil)
        routeDraft.mapPickActive = false
        routeDraft.activeLegIndex = nil
        routeDraft.errorMessage = nil
        sheetDetent = .medium
        navPath = [.route]
        recomputeRouteIfReady()
    }

    public func setRouteEndpoint(_ endpoint: RouteEndpoint, for field: RouteField) {
        switch field {
        case .from: routeDraft.from = endpoint
        case .to: routeDraft.to = endpoint
        }
        routeDraft.picking = nil
        routeDraft.mapPickActive = false
        routeDraft.activeLegIndex = nil
        routeDraft.errorMessage = nil
        sheetDetent = .medium
        recomputeRouteIfReady()
    }

    public func swapRouteEndpoints() {
        let oldFrom = routeDraft.from
        routeDraft.from = routeDraft.to
        routeDraft.to = oldFrom
        routeDraft.activeLegIndex = nil
        recomputeRouteIfReady()
    }

    public func setRouteMax(_ max: MaxDifficulty) {
        guard routeDraft.max != max else { return }
        routeDraft.max = max
        routeDraft.activeLegIndex = nil
        Task { [files] in
            try? await files.writeJSON(RoutePrefs(max: max), to: "route-prefs.json")
        }
        recomputeRouteIfReady()
    }

    public func startRouteMapPick(for field: RouteField) {
        routeDraft.picking = field
        routeDraft.mapPickActive = true
        sheetDetent = .height(152)
    }

    public func handleMapTap(lon: Double, lat: Double) {
        guard routeDraft.mapPickActive, let field = routeDraft.picking else { return }
        setRouteEndpoint(RouteEndpoint(label: "Punt op de kaart", lon: lon, lat: lat), for: field)
    }

    public func selectRouteLeg(_ index: Int) {
        routeDraft.activeLegIndex = (routeDraft.activeLegIndex == index) ? nil : index
        if let leg = routeDraft.outcome?.legs?[safe: index], let coords = leg.coords {
            let pts = coords.flatMap { $0 }
            if let bbox = Self.boundsFromPoints(pts) {
                issueCamera(.fitBounds(bbox, animated: true))
            }
        }
        Task { await syncRouteOverlay() }
    }

    public func recomputeRouteIfReady() {
        routeTask?.cancel()
        guard let from = routeDraft.from, let to = routeDraft.to, let area = activeArea, let core else {
            routeDraft.outcome = nil
            routeDraft.isCalculating = false
            Task { await syncRouteOverlay() }
            return
        }

        let maxDiff = routeDraft.max
        routeDraft.isCalculating = true
        routeDraft.errorMessage = nil
        routeDraft.activeLegIndex = nil

        routeTask = Task { [weak self] in
            guard let self else { return }
            let padded = OfflineStore.paddedBounds(for: area)
            _ = await self.dem.preloadTiles(for: padded, maxConcurrent: 6)
            if Task.isCancelled { return }
            let elev = self.dem.syncElevationProvider()
            do {
                let outcome = try await core.planRoute(from: from, to: to, max: maxDiff, elevation: elev)
                if Task.isCancelled { return }
                self.routeDraft.isCalculating = false
                self.routeDraft.outcome = outcome
                if !outcome.ok {
                    self.routeDraft.errorMessage = Self.routeErrorMessage(outcome.error)
                }
                await self.syncRouteOverlay()
                if outcome.ok, let lines = outcome.result?.lines {
                    let pts = lines.flatMap { $0.coords }
                    if let bbox = Self.boundsFromPoints(pts) {
                        self.issueCamera(.fitBounds(bbox, animated: true))
                    }
                }
            } catch {
                if Task.isCancelled { return }
                self.routeDraft.isCalculating = false
                self.routeDraft.errorMessage = "Route berekenen mislukt."
            }
        }
    }

    public func clearRouteOverlay() {
        routeTask?.cancel()
        routeDraft.mapPickActive = false
        routeDraft.picking = nil
        routeDraft.activeLegIndex = nil
        if mapSources.routeLinesJSON != MapSourcesSnapshot.emptyGeoJSON || mapSources.routePointsJSON != MapSourcesSnapshot.emptyGeoJSON {
            mapSources.routeLinesJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.routePointsJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.routeRev += 1
        }
    }

    private func syncRouteOverlay() async {
        guard let core, let area = activeArea else { return }
        if let geo = try? await core.routeGeoJSON(
            outcome: routeDraft.outcome,
            activeLegIndex: routeDraft.activeLegIndex,
            from: routeDraft.from,
            to: routeDraft.to,
            convention: area.rc
        ) {
            mapSources.routeLinesJSON = geo.lines
            mapSources.routePointsJSON = geo.points
            mapSources.routeRev += 1
        }
    }

    private static func routeErrorMessage(_ code: String?) -> String {
        switch code {
        case "too-far-from": return "Het beginpunt ligt te ver van de pistes en liften."
        case "too-far-to": return "De bestemming ligt te ver van de pistes en liften."
        case "same-spot": return "Beginpunt en bestemming liggen op dezelfde plek."
        default: return "Geen route gevonden tussen deze twee punten."
        }
    }

    private static func boundsFromPoints(_ pts: [[Double]]) -> [Double]? {
        guard !pts.isEmpty else { return nil }
        var w = 180.0, s = 90.0, e = -180.0, n = -90.0
        for p in pts where p.count >= 2 {
            w = min(w, p[0]); e = max(e, p[0])
            s = min(s, p[1]); n = max(n, p[1])
        }
        return [w - 0.002, s - 0.0013, e + 0.002, n + 0.0013]
    }

    // MARK: - "Waar ben ik?"

    public func runWhereAmI() async {
        isLocatingWhereAmI = true
        whereAmIError = nil
        defer { isLocatingWhereAmI = false }

        guard let coord = await location.requestCurrentLocation() else {
            whereAmIError = "Zet locatie aan voor de Skikaart in Instellingen."
            return
        }
        issueCamera(.flyTo(lon: coord.longitude, lat: coord.latitude, zoom: 15.0, animated: true))

        var desc: String?
        let ele = await dem.elevation(lon: coord.longitude, lat: coord.latitude)
        if let core {
            if let area = activeArea {
                _ = await dem.preloadTiles(for: area.b, maxConcurrent: 4)
                let elev = dem.syncElevationProvider()
                desc = try? await core.describeNearCurrentArea(lon: coord.longitude, lat: coord.latitude, elevation: elev)
            }
            let whereText = desc ?? (activeArea.map { "in \($0.n)" } ?? "hier")
            let eleText: String
            if let ele {
                let formatted = (try? await core.formatMeters(ele)) ?? "\(Int(ele.rounded())) m"
                eleText = ", op \(formatted)"
            } else {
                eleText = ""
            }
            let sentence = "Ik ben \(whereText)\(eleText)."
            let cleanedName: String
            if let desc {
                cleanedName = desc
                    .replacingOccurrences(of: "bij ", with: "")
                    .replacingOccurrences(of: "op ", with: "")
            } else {
                cleanedName = "Hier"
            }
            let payload = SharedPayload(
                kind: "waar",
                lon: coord.longitude,
                lat: coord.latitude,
                name: cleanedName,
                area: activeArea?.id
            )
            let url = (try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload))
                ?? AppConstants.webBase.absoluteString
            whereAmIResult = WhereAmIResult(text: sentence, shareURL: url, lon: coord.longitude, lat: coord.latitude)
            if family.creds != nil {
                await family.shareLocationText(sentence, lon: coord.longitude, lat: coord.latitude, areaId: activeArea?.id)
            }
        }
    }

    // MARK: - Offline, Skidag, Familie & 3D

    public func openOffline() {
        isSearchActive = false
        sheetDetent = .medium
        navPath = [.offline]
    }

    public func saveActiveAreaOffline() {
        guard let area = activeArea, let core else { return }
        Task {
            await offline.saveArea(area, core: core, areaStore: areaStore, placeStore: placeStore, demStore: dem)
        }
    }

    public func retryActiveAreaOfflineMissing() {
        guard let area = activeArea, let core else { return }
        Task {
            await offline.retryMissing(area, core: core, areaStore: areaStore, placeStore: placeStore, demStore: dem)
        }
    }

    public func removeActiveAreaOffline() {
        guard let area = activeArea else { return }
        Task {
            await offline.removeArea(area.id)
        }
    }

    public func openTrack() {
        isSearchActive = false
        sheetDetent = .medium
        navPath = [.track]
    }

    public func syncTrackOverlay() {
        let geo = track.trackGeoJSON
        if mapSources.trackJSON != geo {
            mapSources.trackJSON = geo
            mapSources.trackRev += 1
        }
    }

    public func clearTrackOverlay() {
        if mapSources.trackJSON != MapSourcesSnapshot.emptyGeoJSON {
            mapSources.trackJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.trackRev += 1
        }
    }

    public func syncFamilyOverlay() {
        let geo = family.familyGeoJSON
        if mapSources.familyJSON != geo {
            mapSources.familyJSON = geo
            mapSources.familyRev += 1
        }
    }

    public func openFamily(code: String? = nil) {
        isSearchActive = false
        if let code {
            family.pendingInviteCode = code
        }
        sheetDetent = .large
        navPath = [.family(inviteCode: code)]
    }

    public func openRun3D(run: RunSummary, fly: Bool) {
        guard let area = activeArea else { return }
        let title = !run.props.name.isEmpty
            ? run.props.name
            : (!run.props.ref.isEmpty ? "Piste \(run.props.ref)" : "Piste")
        active3D = Run3DPresentation(areaId: area.id, group: run.key, title: title, fly: fly)
    }

    public func onNavPathChanged() {
        let keepsSelection = navPath.contains {
            if case .run = $0 { return true }
            if case .lift = $0 { return true }
            return false
        }
        if !keepsSelection {
            if selectedKey != nil { selectedKey = nil }
            clearProfileCursor()
        }
        let keepsRoute = navPath.contains {
            if case .route = $0 { return true }
            return false
        }
        if !keepsRoute {
            clearRouteOverlay()
        }
    }

    // MARK: - Kaartinteractie & Locatie

    public func handleMapPick(_ pick: MapPick) {
        if routeDraft.mapPickActive { return }
        switch pick {
        case let .area(id):
            if let found = areas.first(where: { $0.id == id }) {
                openArea(found)
            }
        case let .cluster(lon, lat):
            issueCamera(.flyTo(lon: lon, lat: lat, zoom: 8.5, animated: true))
        case let .run(areaId, group):
            if !areaId.isEmpty, areaId != activeArea?.id, let other = areas.first(where: { $0.id == areaId }) {
                openArea(other)
                Task { [weak self] in
                    await self?.activeLoadTask?.value
                    if let match = self?.runs.first(where: { $0.key == group || $0.props.group == group }) {
                        self?.selectRun(match)
                    }
                }
                return
            }
            if let match = runs.first(where: { $0.key == group || $0.props.group == group }) {
                selectRun(match)
            }
        case let .lift(areaId, id):
            if !areaId.isEmpty, areaId != activeArea?.id, let other = areas.first(where: { $0.id == areaId }) {
                openArea(other)
                Task { [weak self] in
                    await self?.activeLoadTask?.value
                    if let match = self?.lifts.first(where: { $0.id == id }) {
                        self?.selectLift(match)
                    }
                }
                return
            }
            if let match = lifts.first(where: { $0.id == id }) {
                selectLift(match)
            }
        case let .poi(id):
            if let match = pois.first(where: { $0.id == id }) {
                selectPoi(match)
            }
        }
    }

    public func locateUser() async {
        guard let coord = await location.requestCurrentLocation() else { return }
        issueCamera(.flyTo(lon: coord.longitude, lat: coord.latitude, zoom: 13.5, animated: true))
        if let core {
            if let nearest = try? await core.nearestArea(lon: coord.longitude, lat: coord.latitude),
               nearest.inside || nearest.km < 5,
               activeArea?.id != nearest.area.id {
                openArea(nearest.area)
            }
            var computed: [NearbyAreaEntry] = []
            for a in areas {
                guard a.p.count >= 2 else { continue }
                let dLat = (a.p[1] - coord.latitude) * 111.0
                let dLon = (a.p[0] - coord.longitude) * 111.0 * cos(coord.latitude * .pi / 180)
                let km = hypot(dLat, dLon)
                if km <= 120 { computed.append(NearbyAreaEntry(area: a, km: km)) }
            }
            nearbyToUserAreas = Array(computed.sorted { $0.km < $1.km }.prefix(6))
        }
    }

    // MARK: - Deep links & `-skikaartStart`

    public func handleDeepLink(_ raw: String) async {
        let stripped = raw
            .replacingOccurrences(of: "skikaart://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = stripped.split(separator: "/").map(String.init)
        guard let head = parts.first else { return }

        switch head {
        case "zoek":
            openSearch()
        case "gebied":
            guard parts.count >= 2 else { return }
            let areaId = parts[1]
            if let found = areas.first(where: { $0.id == areaId }) {
                openArea(found, animated: false)
                if parts.count >= 3 {
                    await activeLoadTask?.value
                    let sub = parts[2]
                    if sub == "zoek" {
                        openSearch()
                    } else if sub == "piste", parts.count >= 4 {
                        let key = parts[3].removingPercentEncoding ?? parts[3]
                        if let run = runs.first(where: { $0.key == key || $0.props.ref == key }) {
                            selectRun(run)
                        }
                    } else if sub == "vlucht", parts.count >= 4 {
                        let key = parts[3].removingPercentEncoding ?? parts[3]
                        if let run = runs.first(where: { $0.key == key || $0.props.ref == key }) {
                            selectRun(run)
                            openRun3D(run: run, fly: true)
                        }
                    } else if sub == "lift", parts.count >= 4 {
                        let id = parts[3].removingPercentEncoding ?? parts[3]
                        if let lift = lifts.first(where: { $0.id == id || $0.props.ref == id }) {
                            selectLift(lift)
                        }
                    } else if sub == "route" {
                        if parts.count >= 4, let core {
                            let pair = (parts[3].removingPercentEncoding ?? parts[3]).split(separator: "-").map(String.init)
                            if pair.count >= 2,
                               let fromRun = runs.first(where: { $0.key == pair[0] || $0.props.ref == pair[0] }),
                               let toRun = runs.first(where: { $0.key == pair[1] || $0.props.ref == pair[1] }) {
                                _ = await dem.preloadTiles(for: OfflineStore.paddedBounds(for: found), maxConcurrent: 6)
                                let elev = dem.syncElevationProvider()
                                let fromEp = try? await core.runStartEndpoint(runKey: fromRun.key, elevation: elev)
                                let toEp = try? await core.runStartEndpoint(runKey: toRun.key, elevation: elev)
                                openRoute(to: toEp, from: fromEp)
                                return
                            }
                        }
                        openRoute()
                    } else if sub == "bewaar" {
                        openOffline()
                        saveActiveAreaOffline()
                    }
                }
            }
        case "skidag":
            if parts.count >= 2, parts[1] == "start" {
                _ = await track.start(areaId: activeArea?.id, askNotifications: false)
            }
            openTrack()
        case "familie":
            let code = parts.count >= 2 ? parts[1].uppercased() : nil
            openFamily(code: code)
        default:
            break
        }
    }

    // MARK: - Interne hulpen

    private func issueCamera(_ kind: CameraCommandKind) {
        let cmd = CameraCommand(id: nextCameraId, kind: kind)
        nextCameraId += 1
        cameraCommand = cmd
    }

    private func refreshWorldAreasSource() async {
        guard let core else { return }
        if let geo = try? await core.worldAreasGeoJSON(hiddenAreaId: activeArea?.id) {
            mapSources.worldAreasJSON = geo
            mapSources.worldRev += 1
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

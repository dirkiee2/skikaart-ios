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

/// Centrale appstatus (vervangt `src/state.tsx`). Draait op `@MainActor` met zwaar rekenwerk in `SkiCore`.
@MainActor
@Observable
public final class AppModel {
    public let location = LocationService()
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

    public func openRoute() {
        isSearchActive = false
        sheetDetent = .medium
        navPath = [.route]
    }

    public func openOffline() {
        isSearchActive = false
        sheetDetent = .medium
        navPath = [.offline]
    }

    public func openTrack() {
        isSearchActive = false
        sheetDetent = .medium
        navPath = [.track]
    }

    public func openFamily(code: String? = nil) {
        isSearchActive = false
        sheetDetent = .large
        navPath = [.family(inviteCode: code)]
    }

    public func onNavPathChanged() {
        let keepsSelection = navPath.contains {
            if case .run = $0 { return true }
            if case .lift = $0 { return true }
            return false
        }
        if !keepsSelection && selectedKey != nil {
            selectedKey = nil
        }
    }

    // MARK: - Kaartinteractie & Locatie

    public func handleMapPick(_ pick: MapPick) {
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
            // Werk "In de buurt" bij voor het Welkom-scherm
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
                        let key = parts[3]
                        if let run = runs.first(where: { $0.key == key || $0.props.ref == key }) {
                            selectRun(run)
                        }
                    } else if sub == "lift", parts.count >= 4 {
                        let id = parts[3]
                        if let lift = lifts.first(where: { $0.id == id || $0.props.ref == id }) {
                            selectLift(lift)
                        }
                    } else if sub == "route" {
                        openRoute()
                    } else if sub == "bewaar" {
                        openOffline()
                    }
                }
            }
        case "skidag":
            openTrack()
        case "familie":
            let code = parts.count >= 2 ? parts[1] : nil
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

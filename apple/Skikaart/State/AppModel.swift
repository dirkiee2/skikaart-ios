import CoreLocation
import Foundation
import Observation
import SwiftUI

public enum AppTab: Hashable, Sendable {
    case map
    case track
    case family
    case saved
    case search
}

public enum MapAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case automatic = "Automatisch"
    case light = "Licht"
    case dark = "Donker"

    public var id: String { rawValue }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .automatic: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public func resolvesDark(systemIsDark: Bool) -> Bool {
        switch self {
        case .automatic: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }
}

public struct SavedPlace: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let kind: String
    public let lon: Double
    public let lat: Double
    public let ele: Int?
    public let near: String?
    public let areaId: String?
    public let areaName: String?

    public var asPoi: Poi {
        Poi(id: id, name: name, kind: kind, lon: lon, lat: lat, ele: ele, onSlope: true, near: near)
    }
}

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
    case weather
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

/// Gegevens van één skigebied klaar om samen te voegen tot kaartbronnen (`{"area":…,"data":…}`).
private struct AreaEntry: Sendable {
    let area: SkiArea
    let fragment: String

    init?(area: SkiArea, dataJSON: String) {
        guard let bytes = try? JSONEncoder().encode(area), let areaJSON = String(data: bytes, encoding: .utf8) else {
            return nil
        }
        self.area = area
        self.fragment = "{\"area\":\(areaJSON),\"data\":\(dataJSON)}"
    }
}

/// Filteropties op het tabblad Plekken in een skigebied.
public enum PlaceFilter: String, CaseIterable, Identifiable, Sendable {
    case onSlope = "Op de berg"
    case food = "Eten & drinken"
    case views = "Uitzicht"
    case practical = "WC & EHBO"
    case services = "Parkeren & verhuur"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .onSlope: return "mountain.2.fill"
        case .food: return "fork.knife"
        case .views: return "binoculars.fill"
        case .practical: return "cross.case.fill"
        case .services: return "parkingsign.circle.fill"
        }
    }

    public func matches(_ poi: Poi) -> Bool {
        switch self {
        case .onSlope:
            return poi.onSlope == true && poi.kind != "station"
        case .food:
            return ["restaurant", "hut", "cafe", "bar"].contains(poi.kind)
        case .views:
            return ["viewpoint", "peak"].contains(poi.kind)
        case .practical:
            return ["toilets", "medical", "shelter"].contains(poi.kind)
        case .services:
            return ["parking", "shop", "bus", "info", "atm"].contains(poi.kind)
        }
    }
}

/// Alles wat de 3D-kaart nodig heeft: het kaartbeeld en de kaartstijl met de huidige pistes, liften en plekken.
public struct Map3DPresentation: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let title: String
    public let lon: Double
    public let lat: Double
    public let zoom: Double
    public let bearing: Double
    public let isDark: Bool
    public let styleJSON: String
    public let sources: MapSourcesSnapshot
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
    let watchLink = WatchLink()
    private let pauseReminder = PauseReminder()
    private let recordNotifier = RecordNotifier()
    /// Pistes per gebied, zodat de voortgang bij een skidag het gebiedsbestand maar één keer leest.
    private var areaRunKeys: [String: Set<String>] = [:]
    public let family = FamilyModel()
    public let skiedRuns = SkiedRunsStore()
    public let liveActivity = LiveActivityManager()
    private let files = FileStore.shared
    private let areaStore = AreaStore()
    private let placeStore = PlaceStore()
    private let weatherStore = WeatherStore()
    public private(set) var core: SkiCore?

    // Pistevulling (stap 1 pistekiezer)
    public let runFill = RunFillController()
    public let runProfiles = RunProfileCache()
    public private(set) var runFillFocusSelKey: String?
    public private(set) var runFillStart: [Double]?
    /// De piste waarvoor focus, startpunt en label klaarstaan: met vulling (lijn) of zonder (vlak).
    public private(set) var runHighlightKey: String?
    public let runPickerAnchor = RunPickerAnchor()
    private var runFillRequestKey: String?

    // Pistekiezer (stand B); functies in AppModel+RunPicker.swift
    public var runPicker: RunPickerState?
    @ObservationIgnored var runPickerPrefetchTask: Task<Void, Never>?

    // Tabbladen & modale presentatie (iOS 26 Liquid Glass TabView)
    public enum MapSheetKind: String, Identifiable, Sendable {
        case safety
        case area
        case layers

        public var id: String { rawValue }
    }

    public var selectedTab: AppTab = .map
    public var activeMapSheet: MapSheetKind?

    public var isMapSheetPresented: Bool {
        get { activeMapSheet == .area }
        set {
            if newValue {
                activeMapSheet = .area
            } else if activeMapSheet == .area {
                activeMapSheet = nil
            }
        }
    }

    public var isMapLayersPresented: Bool {
        get { activeMapSheet == .layers }
        set {
            if newValue {
                activeMapSheet = .layers
            } else if activeMapSheet == .layers {
                activeMapSheet = nil
            }
        }
    }

    // Kaartstijl, lagen & weergavevoorkeur (#1)
    nonisolated private static let appearanceKey = "skikaart.appearanceMode"
    nonisolated private static let layerFoodKey = "skikaart.layer.food"
    nonisolated private static let layerViewsKey = "skikaart.layer.views"
    nonisolated private static let layerPracticalKey = "skikaart.layer.practical"
    nonisolated private static let layerServicesKey = "skikaart.layer.services"
    nonisolated private static let layerSkiedKey = "skikaart.layer.skiedRuns"

    public var appearanceMode: MapAppearanceMode = {
        if let raw = UserDefaults.standard.string(forKey: AppModel.appearanceKey),
           let parsed = MapAppearanceMode(rawValue: raw) {
            return parsed
        }
        return .automatic
    }()
    public var showFoodPois: Bool = UserDefaults.standard.object(forKey: AppModel.layerFoodKey) as? Bool ?? true
    public var showViewPois: Bool = UserDefaults.standard.object(forKey: AppModel.layerViewsKey) as? Bool ?? true
    public var showPracticalPois: Bool = UserDefaults.standard.object(forKey: AppModel.layerPracticalKey) as? Bool ?? true
    public var showServicePois: Bool = UserDefaults.standard.object(forKey: AppModel.layerServicesKey) as? Bool ?? true
    public var showSkiedRunsOnMap: Bool = UserDefaults.standard.object(forKey: AppModel.layerSkiedKey) as? Bool ?? true
    public var showTrackOnMap = false
    public var viewingTrackDate: String?
    public var mapTrackColorMode: TrackColorMode = .piste
    private var viewingTrackData: TrackDayData?
    private var viewingTrackMatches: [String: TrackSegmentMatch] = [:]
    public var trackNavigationPath: [String] = []
    public private(set) var isImportingTracks = false
    public var importBannerMessage: String?
    public var importErrorMessage: String?

    public var mapStyleJSON: String = ""
    public var mapStyleRevision: Int = 0
    public var mapSources = MapSourcesSnapshot()
    public var cameraCommand: CameraCommand?
    private var nextCameraId = 1
    public private(set) var isDarkMode = false
    private var lastSystemIsDark = false

    // Gebiedenindex & actief gebied
    public private(set) var areas: [SkiArea] = []
    private var areasById: [String: SkiArea] = [:]
    public private(set) var biggestAreas: [SkiArea] = []
    public private(set) var nearbyToUserAreas: [NearbyAreaEntry] = []
    public private(set) var activeArea: SkiArea?
    public private(set) var activeAreaPlaceText: String = ""
    public private(set) var activeComposition: [CompositionSegment] = []
    public private(set) var nearbyAreas: [SkiArea] = []
    public private(set) var runs: [RunSummary] = []
    public private(set) var lifts: [LiftSummary] = []
    public private(set) var pois: [Poi] = []
    public private(set) var isLoadingPlaces = false

    // Weer & sneeuwbericht (#6)
    public private(set) var activeWeather: WeatherSnapshot?
    public private(set) var isLoadingWeather = false
    private var weatherTask: Task<Void, Never>?

    // Automatische piste- & liftherkenning (#3)
    public private(set) var trackMatches: [String: TrackSegmentMatch] = [:]
    public private(set) var isMatchingTrack = false
    private var trackMatchTask: Task<Void, Never>?
    private var lastMatchedSignature = ""
    private var finishedRunEnd = 0.0

    // UI-staat
    public var areaTab: AreaTab = .runs
    public var colorFilterHex: String?
    public var skiedRunFilter: SkiedRunFilter = .all
    public var placeFilter: PlaceFilter?
    public var selectedKey: String?
    public var sheetDetent: PresentationDetent = .medium
    public var navPath: [SheetRoute] = []
    public var active3D: Run3DPresentation?
    public var activeMap3D: Map3DPresentation?

    // Kaartbeeld & pistes van gebieden in beeld (ook zonder geopend gebied)
    public private(set) var viewport: MapViewport?
    private var activeEntries: [AreaEntry] = []
    private var browseEntries: [AreaEntry] = []
    private var areaDataCache: [String: String] = [:]
    private var areaDataCacheOrder: [String] = []
    private var browseTask: Task<Void, Never>?
    private var browsePlacesAreaId: String?
    private var browsePois: [Poi] = []
    private var activeAreaPoisTruncated = false
    private var selectedPoiCache: Poi?
    private var skiSourcesGeneration = 0
    private static let browseMinZoom = 10.0
    private static let browsePlacesMinZoom = 11.5

    // Mijn skigebieden en favoriete hutten/plekken (in UserDefaults)
    nonisolated private static let favoritesKey = "skikaart.favoriteAreaIds"
    nonisolated private static let recentsKey = "skikaart.recentAreaIds"
    nonisolated private static let favoritePlacesKey = "skikaart.favoritePlaces"
    public private(set) var favoriteAreaIds: [String] = UserDefaults.standard.stringArray(forKey: AppModel.favoritesKey) ?? []
    public private(set) var recentAreaIds: [String] = UserDefaults.standard.stringArray(forKey: AppModel.recentsKey) ?? []
    public private(set) var favoritePlaces: [SavedPlace] = {
        guard let data = UserDefaults.standard.data(forKey: AppModel.favoritePlacesKey),
              let decoded = try? JSONDecoder().decode([SavedPlace].self, from: data) else {
            return []
        }
        return decoded
    }()

    // Routeplanner & "Waar ben ik?"
    public var routeDraft = RouteDraft()
    public var whereAmIResult: WhereAmIResult?
    public var isLocatingWhereAmI = false
    public var whereAmIError: String?

    // Zoeken & "Vraag de berg"
    public var isSearchActive = false
    public var wantsSearchFocus = false
    public var searchQuery = ""
    public var searchResults = SearchResults()
    public private(set) var genUICanvas: SkiGenUICanvas?
    public private(set) var isAnsweringMountainQuestion = false
    private var preSearchDetent: PresentationDetent = .medium

    // Statusmeldingen
    public var isBootstrapping = true
    public var isLoadingArea = false
    public var errorMessage: String?
    public var statusBanner: String?

    private var currentConvention: RunConvention = .europe
    private var activeLoadTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var placesTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var genUITask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?

    public var hasBrowsePois: Bool {
        !browsePois.isEmpty
    }

    public var searchPrompt: String {
        "Zoek of stel een vraag"
    }

    public func area(byId id: String) -> SkiArea? {
        areasById[id]
    }

    public func poi(byId id: String) -> Poi? {
        if let found = pois.first(where: { $0.id == id }) { return found }
        if let found = browsePois.first(where: { $0.id == id }) { return found }
        if let saved = favoritePlaces.first(where: { $0.id == id }) { return saved.asPoi }
        if selectedPoiCache?.id == id { return selectedPoiCache }
        return nil
    }

    public var detentKind: SheetDetentKind {
        if sheetDetent == .large { return .large }
        if sheetDetent == .medium { return .medium }
        return .peek
    }

    public func bootstrap(initialTarget: String?, isDark: Bool = false) async {
        do {
            self.lastSystemIsDark = isDark
            let effectiveDark = appearanceMode.resolvesDark(systemIsDark: isDark)
            self.isDarkMode = effectiveDark
            let skiCore = try SkiCore()
            self.core = skiCore
            self.mapStyleJSON = try await skiCore.fullNativeMapStyleJSON(convention: .europe, dark: effectiveDark)
            self.mapStyleRevision += 1

            track.onForcedStop = { [weak self] in self?.stopSkiDay() }
            track.onMovedWhilePaused = { [weak self] in self?.pauseReminder.movedAway() }
            SkiDayPauseRelay.handler = { [weak self] paused in
                guard let self, self.track.isRecording else { return false }
                if paused { self.pauseSkiDay() } else { self.resumeSkiDay() }
                return true
            }
            track.onRecordedPoint = { [weak self] point in
                self?.family.handleTrackedPoint(point)
            }
            track.onStatsChanged = { [weak self] in
                self?.handleTrackStatsChanged()
            }
            SkiDayIntentRouter.shared.handler = { [weak self] action in
                guard let self else { return }
                switch action {
                case .startSkiDay:
                    _ = await self.startSkiDay(askNotifications: true)
                    self.openTrack()
                case .stopSkiDay:
                    self.stopSkiDay()
                }
            }

            await files.excludeDownloadsFromBackup()
            await offline.loadRecords()
            await skiedRuns.load()
            await track.loadInitialState()
            if !track.isRecording {
                pauseReminder.cancel()
                liveActivity.cleanupOrphanedActivitiesIfIdle()
            }
            await family.loadInitialState()
            watchLink.connect(to: self)
            syncFamilyOverlay()
            if let prefs: RoutePrefs = await files.readJSON("route-prefs.json", as: RoutePrefs.self) {
                routeDraft.max = prefs.max
            }

            let index = try await areaStore.loadIndex()
            self.areas = index.areas
            self.areasById = Dictionary(index.areas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.biggestAreas = Array(index.areas.sorted { $0.km > $1.km }.prefix(15))
            _ = try await skiCore.loadAreas(json: index.areasJSON)
            await refreshWorldAreasSource()

            self.isBootstrapping = false
            self.errorMessage = nil
            if let vp = viewport {
                handleViewportChange(vp)
            }
            handleTrackStatsChanged()

            if let pending = SkiDayIntentRouter.shared.consumePending() {
                switch pending {
                case .startSkiDay:
                    _ = await startSkiDay(askNotifications: true)
                    openTrack()
                case .stopSkiDay:
                    stopSkiDay()
                }
            }

            if let initialTarget, !initialTarget.isEmpty {
                await handleDeepLink(initialTarget)
            }
        } catch {
            self.isBootstrapping = false
            self.errorMessage = "Kon skigebieden niet laden: \(error.localizedDescription)"
        }
    }

    public func setSystemDarkMode(_ systemIsDark: Bool) {
        lastSystemIsDark = systemIsDark
        applyEffectiveDarkMode()
    }

    public func setAppearanceMode(_ mode: MapAppearanceMode) {
        guard appearanceMode != mode else { return }
        appearanceMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.appearanceKey)
        applyEffectiveDarkMode()
    }

    private func applyEffectiveDarkMode() {
        let dark = appearanceMode.resolvesDark(systemIsDark: lastSystemIsDark)
        guard isDarkMode != dark else { return }
        isDarkMode = dark
        guard let core else { return }
        let convention = currentConvention
        Task { [weak self] in
            guard let self, let updated = try? await core.fullNativeMapStyleJSON(convention: convention, dark: dark) else { return }
            guard self.isDarkMode == dark else { return }
            self.mapStyleJSON = updated
            self.mapStyleRevision += 1
        }
    }

    public func setPoiLayerVisibility(food: Bool? = nil, views: Bool? = nil, practical: Bool? = nil, services: Bool? = nil) {
        if let food {
            showFoodPois = food
            UserDefaults.standard.set(food, forKey: Self.layerFoodKey)
        }
        if let views {
            showViewPois = views
            UserDefaults.standard.set(views, forKey: Self.layerViewsKey)
        }
        if let practical {
            showPracticalPois = practical
            UserDefaults.standard.set(practical, forKey: Self.layerPracticalKey)
        }
        if let services {
            showServicePois = services
            UserDefaults.standard.set(services, forKey: Self.layerServicesKey)
        }
        Task { await refreshPlacesSource() }
    }

    public func setShowSkiedRunsOnMap(_ enabled: Bool) {
        guard showSkiedRunsOnMap != enabled else { return }
        showSkiedRunsOnMap = enabled
        UserDefaults.standard.set(enabled, forKey: Self.layerSkiedKey)
        Task { await refreshSkiedRunsSource() }
    }

    /// Bij terugkeer in de app en rond middernacht. Het spoor op de kaart gaat mee naar de nieuwe dag.
    func refreshDay() async {
        if viewingTrackData == nil, viewingTrackDate == track.liveDate { viewingTrackDate = TrackAnalyzer.todayDateString() }
        await track.refreshDay()
    }

    public func setShowTrackOnMap(_ enabled: Bool) {
        showTrackOnMap = enabled
        if enabled {
            if viewingTrackDate == nil {
                viewingTrackDate = track.selectedDate
            }
            syncTrackOverlay()
        } else {
            viewingTrackDate = nil
            viewingTrackData = nil
            viewingTrackMatches = [:]
            clearTrackOverlay()
        }
    }

    public func closeRecordedDayOnMap() {
        viewingTrackDate = nil
        viewingTrackData = nil
        viewingTrackMatches = [:]
        if !track.isRecording {
            showTrackOnMap = false
            clearTrackOverlay()
        } else {
            syncTrackOverlay()
        }
    }

    public func setMapTrackColorMode(_ mode: TrackColorMode) {
        guard mapTrackColorMode != mode else { return }
        mapTrackColorMode = mode
        if showTrackOnMap || track.isRecording {
            syncTrackOverlay()
        }
    }

    public func toggleMapTrackColorMode() {
        setMapTrackColorMode(mapTrackColorMode == .piste ? .speed : .piste)
    }

    public func mapShowsPoi(kind: String) -> Bool {
        switch kind {
        case "restaurant", "hut", "cafe", "bar":
            return showFoodPois
        case "viewpoint", "peak":
            return showViewPois
        case "toilets", "medical", "shelter":
            return showPracticalPois
        case "parking", "shop", "info", "bus", "atm":
            return showServicePois
        default:
            return true
        }
    }

    public func handleTabChanged(to tab: AppTab) {
        if tab != .map {
            isMapSheetPresented = false
            isMapLayersPresented = false
        }
        if tab == .search {
            isSearchActive = true
        } else {
            isSearchActive = false
            wantsSearchFocus = false
        }
    }

    // MARK: - Gebied openen & sluiten

    public func openArea(
        _ area: SkiArea,
        snapTo detent: PresentationDetent = .medium,
        animated: Bool = true,
        fitCamera: Bool = true,
        presentSheet: Bool = true
    ) {
        activeLoadTask?.cancel()
        refreshTask?.cancel()
        placesTask?.cancel()
        weatherTask?.cancel()
        runProfiles.reset(areaId: area.id)
        clearRunFill()
        if runPicker != nil {
            runPicker = nil
            runPickerPrefetchTask?.cancel()
            runPickerPrefetchTask = nil
        }
        rememberRecent(area.id)
        browsePlacesAreaId = nil
        browsePois = []

        let previousId = activeArea?.id
        activeArea = area
        whereAmIResult = nil
        clearRouteOverlay()
        routeDraft.from = nil
        routeDraft.to = nil
        routeDraft.outcome = nil
        colorFilterHex = nil
        skiedRunFilter = .all
        placeFilter = nil
        activeAreaPoisTruncated = false
        selectedKey = nil
        statusBanner = nil
        errorMessage = nil
        areaTab = .runs
        isSearchActive = false
        searchQuery = ""
        clearMountainGenUI()
        isLoadingArea = true
        isLoadingPlaces = true
        selectedTab = .map
        sheetDetent = detent
        navPath = []
        isMapSheetPresented = presentSheet

        if previousId != area.id {
            activeWeather = nil
        }
        loadWeatherForActiveArea(area, forceRefresh: false)

        if fitCamera {
            issueCamera(.fitBounds(area.b, animated: animated))
        }

        activeLoadTask = Task { [weak self] in
            guard let self, let core = self.core else { return }
            do {
                if self.currentConvention != area.rc {
                    self.currentConvention = area.rc
                    self.mapStyleJSON = try await core.fullNativeMapStyleJSON(convention: area.rc, dark: self.isDarkMode)
                    self.mapStyleRevision += 1
                }

                let place = try await core.areaPlace(area: area)
                let comp = try await core.composition(area: area)
                let nearAll = try await core.nearbyAreas(areaId: area.id, limit: 6, maxKm: 25)
                let mergeNeighbors = nearAll.filter { $0.km >= 3 }.prefix(4)

                // Hoofdgebied laden (cache-first bij offline)
                let saved = self.offline.record(for: area.id) != nil
                let primaryLoaded = try await self.areaStore.loadAreaData(areaId: area.id, preferCache: saved)
                let shapeJSON = await self.areaStore.loadAreaShapeJSON(areaId: area.id, localOnly: primaryLoaded.fromCache)

                if Task.isCancelled { return }

                // Buurgebieden bijladen voor een doorlopende kaart
                var entries: [AreaEntry] = []
                self.rememberAreaData(area.id, primaryLoaded.dataJSON)
                if let primaryEntry = AreaEntry(area: area, dataJSON: primaryLoaded.dataJSON) {
                    entries.append(primaryEntry)
                }
                for nb in mergeNeighbors {
                    if let nbEntry = await self.loadEntry(nb, localOnly: primaryLoaded.fromCache) {
                        entries.append(nbEntry)
                    }
                }

                if Task.isCancelled { return }

                let entriesJSON = "[\(entries.map(\.fragment).joined(separator: ","))]"
                _ = try await core.loadMergedAreas(
                    entriesJson: entriesJSON,
                    primaryAreaId: area.id,
                    primaryShapeJson: shapeJSON,
                    convention: area.rc
                )

                let loadedRuns = try await core.listedRuns()
                let loadedLifts = try await core.listedLifts()

                if Task.isCancelled { return }

                self.activeAreaPlaceText = place
                self.activeComposition = comp
                self.nearbyAreas = nearAll
                self.runs = loadedRuns
                self.lifts = loadedLifts
                // Een bewaard gebied komt met opzet van het toestel. Alleen een mislukte aanvraag is een melding waard.
                self.statusBanner = primaryLoaded.fromCache && !saved
                    ? "Geen verbinding. Je bekijkt de eerder bewaarde pistes en liften." : nil
                self.isLoadingArea = false

                self.activeEntries = entries
                await self.rebuildSkiSources()
                await self.refreshSkiedRunsSource()
                if !self.track.timelineSegments.isEmpty {
                    self.lastMatchedSignature = ""
                    self.scheduleTrackMatching()
                }

                if previousId != area.id {
                    self.pois = []
                    await self.refreshPlacesSource()
                    await self.refreshWorldAreasSource()
                }

                if saved {
                    self.refreshTask = Task { [weak self] in
                        await self?.refreshSavedArea(area, primaryJSON: primaryLoaded.dataJSON,
                                                     neighbours: Array(mergeNeighbors), shown: entries)
                    }
                }

                self.placesTask = Task { [weak self] in
                    guard let self, let core = self.core else { return }
                    let result = await self.placeStore.loadPlacesResult(area: area, core: core)
                    if Task.isCancelled || self.activeArea?.id != area.id { return }
                    self.pois = Self.sortPlaces(result.pois)
                    self.activeAreaPoisTruncated = result.truncated
                    self.isLoadingPlaces = false
                    await self.refreshPlacesSource()
                    if !self.searchQuery.isEmpty {
                        self.updateSearch(query: self.searchQuery)
                    }
                    if result.truncated, let vp = self.viewport, vp.zoom >= 12.0 {
                        await self.mergeViewportPlacesIntoActiveArea(vp: vp)
                    }
                }
            } catch {
                if Task.isCancelled { return }
                self.isLoadingArea = false
                self.isLoadingPlaces = false
                self.errorMessage = "Kon dit skigebied niet laden."
            }
        }
    }

    /// Een bewaard gebied staat direct op de kaart. Met internet halen we daarna stil nieuwere pistes en ontbrekende buurgebieden op.
    private func refreshSavedArea(_ area: SkiArea, primaryJSON: String, neighbours: [SkiArea], shown: [AreaEntry]) async {
        guard let core else { return }
        let shownIds = Set(shown.map(\.area.id))
        let missing = neighbours.filter { !shownIds.contains($0.id) }
        let stale = await areaStore.isStale(areaId: area.id)
        guard stale || !missing.isEmpty else { return }
        // Eén aanvraag laat zien of er verbinding is. Zonder bereik blijft de bewaarde kaart staan.
        guard let fresh = try? await areaStore.loadAreaData(areaId: area.id), !fresh.fromCache,
              !Task.isCancelled else { return }
        var entries = shown
        let changed = fresh.dataJSON != primaryJSON
        if changed, let entry = AreaEntry(area: area, dataJSON: fresh.dataJSON) {
            rememberAreaData(area.id, fresh.dataJSON)
            entries.removeAll { $0.area.id == area.id }
            entries.insert(entry, at: 0)
        }
        for neighbour in missing {
            if Task.isCancelled { return }
            if let entry = await loadEntry(neighbour) { entries.append(entry) }
        }
        guard changed || entries.count > shown.count else { return }
        let shapeJSON = await areaStore.loadAreaShapeJSON(areaId: area.id)
        guard !Task.isCancelled, activeArea?.id == area.id else { return }
        do {
            _ = try await core.loadMergedAreas(
                entriesJson: "[\(entries.map(\.fragment).joined(separator: ","))]",
                primaryAreaId: area.id,
                primaryShapeJson: shapeJSON,
                convention: area.rc
            )
            let newRuns = try await core.listedRuns()
            let newLifts = try await core.listedLifts()
            guard !Task.isCancelled, activeArea?.id == area.id else { return }
            runs = newRuns
            lifts = newLifts
            activeEntries = entries
            await rebuildSkiSources()
            await refreshSkiedRunsSource()
        } catch {
            // De bewaarde versie staat al op de kaart.
        }
    }

    public func closeArea() {
        if runPicker != nil { closeRunPicker() }
        clearRunFill()
        activeLoadTask?.cancel()
        refreshTask?.cancel()
        placesTask?.cancel()
        weatherTask?.cancel()
        activeArea = nil
        activeAreaPlaceText = ""
        activeComposition = []
        activeWeather = nil
        isLoadingWeather = false
        nearbyAreas = []
        runs = []
        lifts = []
        pois = []
        colorFilterHex = nil
        skiedRunFilter = .all
        placeFilter = nil
        activeAreaPoisTruncated = false
        selectedKey = nil
        statusBanner = nil
        isLoadingArea = false
        isLoadingPlaces = false
        clearMountainGenUI()
        navPath = []
        isMapSheetPresented = false
        sheetDetent = .medium

        activeEntries = []

        Task {
            try? await core?.clearLoadedArea()
            await rebuildSkiSources()
            await refreshSkiedRunsSource()
            await refreshPlacesSource()
            await refreshWorldAreasSource()
            if let vp = viewport {
                await refreshBrowse(for: vp)
            }
        }
    }

    // MARK: - Pistes in beeld zonder geopend gebied

    /// Wordt na elke camerabeweging aangeroepen; laadt (vertraagd) de pistes en liften van de gebieden in beeld.
    public func handleViewportChange(_ vp: MapViewport) {
        viewport = vp
        guard !isBootstrapping else { return }
        browseTask?.cancel()
        browseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            await self?.refreshBrowse(for: vp)
        }
    }

    private func refreshBrowse(for vp: MapViewport) async {
        guard let core, !isBootstrapping, vp.bounds.count == 4 else { return }
        var wanted: [SkiArea] = []
        if vp.zoom >= Self.browseMinZoom {
            wanted = (try? await core.areasInView(bbox: vp.bounds, limit: 5)) ?? []
        }
        let activeIds = Set(activeEntries.map(\.area.id))
        if let activeId = activeArea?.id {
            wanted.removeAll { $0.id == activeId }
        }
        wanted.removeAll { activeIds.contains($0.id) }

        if wanted.map(\.id) != browseEntries.map(\.area.id) {
            var loaded: [AreaEntry] = []
            for candidate in wanted {
                if Task.isCancelled { return }
                if let entry = await loadEntry(candidate) {
                    loaded.append(entry)
                }
            }
            if Task.isCancelled { return }
            browseEntries = loaded
            await rebuildSkiSources()
        }

        await refreshBrowsePlaces(for: vp, candidates: wanted)
    }

    /// Laadt plekken (hutten, restaurants, voorzieningen) voor het zichtbare kaartbeeld bij vrij rondkijken
    /// of als aanvulling voor reusachtige skigebieden (>160 tegels, zoals Dolomiti Superski).
    private func refreshBrowsePlaces(for vp: MapViewport, candidates: [SkiArea]) async {
        guard let core else { return }

        if activeArea != nil {
            if activeAreaPoisTruncated && vp.zoom >= 12.0 {
                await mergeViewportPlacesIntoActiveArea(vp: vp)
            }
            return
        }

        guard vp.zoom >= Self.browsePlacesMinZoom else {
            if !browsePois.isEmpty || browsePlacesAreaId != nil {
                browsePlacesAreaId = nil
                browsePois = []
                await refreshPlacesSource()
            }
            return
        }

        let targetArea = candidates.first(where: { Self.bbox($0.b, contains: vp.lon, vp.lat) }) ?? candidates.first
        browsePlacesAreaId = targetArea?.id
        let found = await placeStore.loadPlacesForViewport(
            bbox: vp.bounds,
            centerLon: vp.lon,
            centerLat: vp.lat,
            maxTiles: 24,
            core: core
        )
        guard !Task.isCancelled, activeArea == nil else { return }
        browsePois = Self.sortPlaces(found)
        await refreshPlacesSource()
    }

    private func mergeViewportPlacesIntoActiveArea(vp: MapViewport) async {
        guard let core, let areaId = activeArea?.id else { return }
        let extra = await placeStore.loadPlacesForViewport(
            bbox: vp.bounds,
            centerLon: vp.lon,
            centerLat: vp.lat,
            maxTiles: 20,
            core: core
        )
        guard !Task.isCancelled, activeArea?.id == areaId, !extra.isEmpty else { return }
        let existingIds = Set(pois.map(\.id))
        let unseen = extra.filter { !existingIds.contains($0.id) }
        guard !unseen.isEmpty else { return }
        let annotated = (try? await core.annotatePois(unseen, maxMeters: 150)) ?? unseen
        let merged = (try? await core.dedupePois(pois + annotated)) ?? (pois + annotated)
        guard activeArea?.id == areaId else { return }
        pois = Self.sortPlaces(merged)
        await refreshPlacesSource()
    }

    private static func sortPlaces(_ list: [Poi]) -> [Poi] {
        let genericNames: Set<String> = [
            "Restaurant", "Berghut", "Café", "Bar", "Uitzichtpunt", "Bergtop",
            "Liftstation", "Toilet", "Parkeerplaats", "Sportwinkel of skiverhuur",
            "Arts of apotheek", "Geldautomaat", "Bushalte", "Hotel of accommodatie",
            "Toeristenbureau", "Schuilhut", "Plek",
        ]
        func rank(_ p: Poi) -> Int {
            let named = !genericNames.contains(p.name)
            let onSlope = p.onSlope == true
            let food = ["restaurant", "hut", "cafe", "bar"].contains(p.kind)
            if named && onSlope && food { return 0 }
            if named && onSlope && p.kind != "station" && p.kind != "lodging" { return 1 }
            if named && food { return 2 }
            if named && ["viewpoint", "peak", "medical", "toilets", "shelter", "place"].contains(p.kind) { return 3 }
            if named && ["shop", "parking", "info", "bus", "atm"].contains(p.kind) { return 4 }
            if named { return 5 }
            return onSlope ? 6 : 7
        }
        return list.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Voegt het geopende gebied (met buren) en de gebieden in beeld samen tot de kaartbronnen.
    private func rebuildSkiSources() async {
        guard let core else { return }
        skiSourcesGeneration += 1
        let generation = skiSourcesGeneration
        let activeIds = Set(activeEntries.map(\.area.id))
        let all = activeEntries + browseEntries.filter { !activeIds.contains($0.area.id) }

        guard !all.isEmpty else {
            mapSources.runsJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.liftsJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.stationsJSON = MapSourcesSnapshot.emptyGeoJSON
            mapSources.areaRev += 1
            return
        }
        let json = "[\(all.map(\.fragment).joined(separator: ","))]"
        guard let merged = try? await core.mergedAreasGeoJSON(entriesJson: json),
              generation == skiSourcesGeneration else { return }
        mapSources.runsJSON = merged.runs
        mapSources.liftsJSON = merged.lifts
        mapSources.stationsJSON = merged.stations
        mapSources.areaRev += 1
    }

    private func refreshPlacesSource() async {
        guard let core else { return }
        let rawList = activeArea != nil ? pois : browsePois
        let list = rawList.filter { mapShowsPoi(kind: $0.kind) }
        let areaId = activeArea?.id ?? browsePlacesAreaId
        var geo = MapSourcesSnapshot.emptyGeoJSON
        if !list.isEmpty, let made = try? await core.placesGeoJSON(list, areaId: areaId) {
            geo = made
        }
        if mapSources.placesJSON != geo {
            mapSources.placesJSON = geo
            mapSources.placesRev += 1
        }
    }

    public func refreshSkiedRunsSource() async {
        guard let core else { return }
        var geo = MapSourcesSnapshot.emptyGeoJSON
        if showSkiedRunsOnMap, let areaId = activeArea?.id {
            let keys = skiedRuns.skiedKeys(in: areaId)
            if !keys.isEmpty, let made = try? await core.skiedRunsGeoJSON(keys: keys) {
                geo = made
            }
        }
        if mapSources.skiedRunsJSON != geo {
            mapSources.skiedRunsJSON = geo
            mapSources.skiedRunsRev += 1
        }
    }

    private func loadEntry(_ area: SkiArea, localOnly: Bool = false) async -> AreaEntry? {
        if let cached = areaDataCache[area.id] {
            return AreaEntry(area: area, dataJSON: cached)
        }
        guard let loaded = try? await areaStore.loadAreaData(areaId: area.id, preferCache: true, localOnly: localOnly) else { return nil }
        rememberAreaData(area.id, loaded.dataJSON)
        return AreaEntry(area: area, dataJSON: loaded.dataJSON)
    }

    private func rememberAreaData(_ areaId: String, _ json: String) {
        areaDataCache[areaId] = json
        areaDataCacheOrder.removeAll { $0 == areaId }
        areaDataCacheOrder.append(areaId)
        while areaDataCacheOrder.count > 10 {
            let evicted = areaDataCacheOrder.removeFirst()
            areaDataCache[evicted] = nil
        }
    }

    private static func bbox(_ b: [Double], contains lon: Double, _ lat: Double) -> Bool {
        b.count == 4 && lon >= b[0] && lon <= b[2] && lat >= b[1] && lat <= b[3]
    }

    // MARK: - Mijn skigebieden & bewaarde plekken (favorieten, offline, recent)

    public func isFavorite(_ areaId: String) -> Bool {
        favoriteAreaIds.contains(areaId)
    }

    public func toggleFavorite(_ areaId: String) {
        if let idx = favoriteAreaIds.firstIndex(of: areaId) {
            favoriteAreaIds.remove(at: idx)
        } else {
            favoriteAreaIds.insert(areaId, at: 0)
        }
        UserDefaults.standard.set(favoriteAreaIds, forKey: Self.favoritesKey)
    }

    public var favoriteAreas: [SkiArea] {
        favoriteAreaIds.compactMap { areasById[$0] }
    }

    public func isFavoritePlace(_ poiId: String) -> Bool {
        favoritePlaces.contains { $0.id == poiId }
    }

    public func toggleFavoritePlace(_ poi: Poi) {
        if let idx = favoritePlaces.firstIndex(where: { $0.id == poi.id }) {
            favoritePlaces.remove(at: idx)
        } else {
            let saved = SavedPlace(
                id: poi.id,
                name: poi.name,
                kind: poi.kind,
                lon: poi.lon,
                lat: poi.lat,
                ele: poi.ele,
                near: poi.near,
                areaId: activeArea?.id,
                areaName: activeArea?.n
            )
            favoritePlaces.insert(saved, at: 0)
        }
        persistFavoritePlaces()
    }

    public func removeFavoritePlace(id: String) {
        favoritePlaces.removeAll { $0.id == id }
        persistFavoritePlaces()
    }

    public func openSavedPlace(_ place: SavedPlace) {
        selectedTab = .map
        let poi = place.asPoi
        if let areaId = place.areaId, activeArea?.id != areaId, let area = areasById[areaId] {
            openArea(area, fitCamera: false)
            Task { [weak self] in
                await self?.activeLoadTask?.value
                self?.selectPoi(poi)
            }
        } else {
            selectPoi(poi)
        }
    }

    private func persistFavoritePlaces() {
        if let data = try? JSONEncoder().encode(favoritePlaces) {
            UserDefaults.standard.set(data, forKey: Self.favoritePlacesKey)
        }
    }

    private func rememberRecent(_ areaId: String) {
        var list = recentAreaIds.filter { $0 != areaId }
        list.insert(areaId, at: 0)
        recentAreaIds = Array(list.prefix(10))
        UserDefaults.standard.set(recentAreaIds, forKey: Self.recentsKey)
    }

    /// Favorieten (in eigen volgorde) gevolgd door offline bewaarde gebieden.
    public var myAreas: [SkiArea] {
        var seen = Set<String>()
        var out: [SkiArea] = []
        for id in favoriteAreaIds {
            if let area = areasById[id], seen.insert(id).inserted {
                out.append(area)
            }
        }
        let offlineAreas = offline.records.keys
            .compactMap { areasById[$0] }
            .sorted { $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending }
        for area in offlineAreas where seen.insert(area.id).inserted {
            out.append(area)
        }
        return out
    }

    /// De snelkoppeling op de kaart blijft ook werken na favoriet maken of downloaden.
    public var resumeArea: SkiArea? {
        for id in recentAreaIds {
            if let area = areasById[id] { return area }
        }
        return myAreas.first
    }

    /// Recent geopende gebieden die niet al bij "Mijn skigebieden" staan.
    public var recentAreas: [SkiArea] {
        let mine = Set(myAreas.map(\.id))
        return recentAreaIds
            .filter { !mine.contains($0) }
            .compactMap { areasById[$0] }
            .prefix(5)
            .map { $0 }
    }

    public func isSavedOffline(_ areaId: String) -> Bool {
        offline.records[areaId]?.isFull == true
    }

    // MARK: - 3D-kaart

    public func openMap3D() {
        guard let vp = viewport, !mapStyleJSON.isEmpty else { return }
        var lon = vp.lon, lat = vp.lat, zoom = vp.zoom
        if let area = activeArea, zoom < Self.browseMinZoom, area.p.count >= 2 {
            lon = area.p[0]
            lat = area.p[1]
            zoom = 12.5
        }
        activeMap3D = Map3DPresentation(
            title: activeArea.map { "3D · \($0.n)" } ?? "3D-kaart",
            lon: lon,
            lat: lat,
            zoom: max(6, zoom - 0.3),
            bearing: vp.bearing,
            isDark: isDarkMode,
            styleJSON: mapStyleJSON,
            sources: mapSources
        )
    }

    public func recenterOnActiveArea() {
        guard let area = activeArea else { return }
        issueCamera(.fitBounds(area.b, animated: true))
    }

    /// Waar de gebruiker naar kijkt, voor het juiste noodnummer zonder GPS.
    var safetySpot: CLLocationCoordinate2D? {
        if let p = activeArea?.p, p.count >= 2 { return .init(latitude: p[1], longitude: p[0]) }
        return viewport.map { .init(latitude: $0.lat, longitude: $0.lon) }
    }

    // MARK: - Zoeken

    /// `focus` zet de cursor meteen in het zoekveld, zodat één tik op "Zoek je skigebied" genoeg is.
    public func openSearch(focus: Bool = true) {
        wantsSearchFocus = focus
        isMapSheetPresented = false
        isSearchActive = true
        selectedTab = .search
        updateSearch(query: searchQuery)
    }

    public func closeSearch() {
        isSearchActive = false
        searchQuery = ""
        searchResults = SearchResults()
        clearMountainGenUI()
        if selectedTab == .search {
            selectedTab = .map
        }
    }

    public func updateSearch(query: String) {
        let previous = searchQuery
        searchQuery = query
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query != previous, let current = genUICanvas, current.query != trimmed {
            clearMountainGenUI()
        }
        guard !trimmed.isEmpty else {
            searchResults = SearchResults()
            return
        }
        searchTask = Task { [weak self] in
            guard let self, let core = self.core else { return }
            let inArea = self.activeArea != nil
            let matchingRuns = inArea ? ((try? await core.filterRuns(query: trimmed)) ?? []) : []
            let matchingLifts = inArea ? ((try? await core.filterLifts(query: trimmed)) ?? []) : []
            let poiPool = inArea ? self.pois : self.browsePois
            let userCoord = self.location.lastCoordinate
            let matchingPlaces = !poiPool.isEmpty
                ? ((try? await core.searchPois(
                    poiPool,
                    query: trimmed,
                    limit: 25,
                    fromLon: userCoord?.longitude,
                    fromLat: userCoord?.latitude
                )) ?? [])
                : []
            let foundAreas = (try? await core.searchAreas(query: trimmed, limit: inArea ? 6 : 20)) ?? []
            if Task.isCancelled { return }
            // Favorieten en offline bewaarde gebieden eerst, verder in de volgorde van de zoekfunctie.
            let mine = Set(self.myAreas.map(\.id))
            let matchingAreas = foundAreas.filter { mine.contains($0.id) } + foundAreas.filter { !mine.contains($0.id) }
            self.searchResults = SearchResults(
                runs: Array(matchingRuns.prefix(25)),
                lifts: Array(matchingLifts.prefix(20)),
                places: matchingPlaces,
                areas: matchingAreas
            )
        }
    }

    // MARK: - Vraag de berg (declaratieve Generative UI)

    /// Contextuele snelle chips bovenaan het Zoeken-tabblad wanneer het zoekveld leeg is.
    public var quickMountainChips: [MountainQuickChip] {
        MountainLocalPlanner.quickChips(for: makeMountainQuestionContext())
    }

    /// Geeft aan of de getypte zoekterm geschikt is om direct als vraag aan "Vraag de berg" te stellen.
    public var canAskCurrentSearchQuery: Bool {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return MountainLocalPlanner.looksLikeNaturalQuestion(trimmed) || searchResults.isEmpty
    }

    public func resolvedMountainOrigin() -> MountainOriginResolution? {
        MountainLocalPlanner.resolveOrigin(in: makeMountainQuestionContext())
    }

    public func makeMountainQuestionContext() -> MountainQuestionContext {
        let skiedKeys: Set<String> = {
            guard let areaId = activeArea?.id else { return [] }
            return Set(skiedRuns.skiedKeys(in: areaId))
        }()
        let userCoord = location.lastCoordinate.map { GeoCoordinate(lon: $0.longitude, lat: $0.latitude) }
        let centerCoord = viewport.map { GeoCoordinate(lon: $0.lon, lat: $0.lat) }
        let areaNames = areasById.mapValues(\.n)

        var suggested: [SkiArea] = []
        var seen: Set<String> = []
        let candidates = myAreas + recentAreas + nearbyToUserAreas.map(\.area) + Array(biggestAreas.prefix(8))
        for area in candidates where !seen.contains(area.id) {
            seen.insert(area.id)
            suggested.append(area)
            if suggested.count >= 6 { break }
        }

        return MountainQuestionContext(
            activeArea: activeArea,
            runs: runs,
            lifts: lifts,
            pois: activeArea != nil ? pois : browsePois,
            skiedRunKeys: skiedKeys,
            activeWeather: activeWeather,
            userCoordinate: userCoord,
            mapCenter: centerCoord,
            daySummaries: Array(track.daySummaries.values),
            areaNamesById: areaNames,
            suggestedAreas: suggested
        )
    }

    public func submitSearchOrQuestion() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if MountainLocalPlanner.looksLikeNaturalQuestion(trimmed) || searchResults.isEmpty {
            askMountain(trimmed)
        }
    }

    public func runQuickMountainChip(_ chip: MountainQuickChip) {
        askMountain(chip.query, directIntent: chip.intent)
    }

    public func askMountain(_ rawQuery: String, directIntent: MountainDirectIntent? = nil) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        genUITask?.cancel()
        isAnsweringMountainQuestion = true

        let context = makeMountainQuestionContext()
        let activeCore = core
        let activeDem = dem
        let activePaddedBounds = activeArea.map { OfflineStore.paddedBounds(for: $0) }

        let routePlanner: MountainRoutePlanner = { from, to, maxDiff in
            guard let activeCore, let padded = activePaddedBounds else { return nil }
            _ = await activeDem.preloadTiles(for: padded, maxConcurrent: 4)
            let elev = activeDem.syncElevationProvider()
            return try? await activeCore.planRoute(from: from, to: to, max: maxDiff, elevation: elev)
        }

        genUITask = Task { [weak self] in
            let canvas = await MountainAssistantService.answer(
                query: trimmed,
                directIntent: directIntent,
                context: context,
                routePlanner: routePlanner,
                onPartial: { [weak self] partialCanvas in
                    await MainActor.run {
                        guard let self, !Task.isCancelled else { return }
                        self.genUICanvas = partialCanvas
                    }
                }
            )
            guard let self, !Task.isCancelled else { return }
            self.genUICanvas = canvas
            self.isAnsweringMountainQuestion = false
        }
    }

    public func clearMountainGenUI() {
        genUITask?.cancel()
        genUITask = nil
        genUICanvas = nil
        isAnsweringMountainQuestion = false
    }

    public func executeGenUIAction(_ action: SkiGenUIAction) {
        switch action {
        case .openRun(let run):
            selectRun(run)
        case .openLift(let lift):
            selectLift(lift)
        case .openPoi(let poi):
            selectPoi(poi)
        case let .startRoute(from, to, max):
            routeDraft.max = max
            openRoute(to: to, from: from)
        case let .adjustRouteStart(to, max):
            routeDraft.max = max
            routeDraft.from = nil
            routeDraft.to = to
            isSearchActive = false
            selectedKey = nil
            clearProfileCursor()
            routeDraft.picking = .from
            routeDraft.mapPickActive = false
            routeDraft.activeLegIndex = nil
            routeDraft.errorMessage = nil
            selectedTab = .map
            sheetDetent = .medium
            navPath = [.route]
            isMapSheetPresented = true
        case .openWeather:
            openWeather()
        case .openSkiDay(let date):
            isSearchActive = false
            isMapSheetPresented = false
            track.selectDay(date)
            selectedTab = .track
            trackNavigationPath = [date]
        case .openTrackTab:
            openTrack()
        case .openArea(let area):
            openArea(area)
        case let .askFollowUp(query, directIntent):
            askMountain(query, directIntent: directIntent)
        }
    }

    // MARK: - Kleurfilter, geskiede pistes (#7), plekfilter, selectie & navigatie

    public func isRunSkied(_ runKey: String) -> Bool {
        guard let areaId = activeArea?.id else { return false }
        return skiedRuns.isSkied(areaId: areaId, runKey: runKey)
    }

    public func skiedRunRecord(_ runKey: String) -> SkiedRunRecord? {
        guard let areaId = activeArea?.id else { return nil }
        return skiedRuns.record(areaId: areaId, runKey: runKey)
    }

    public var skiedCountInActiveArea: Int {
        guard let areaId = activeArea?.id else { return 0 }
        let knownKeys = Set(runs.map(\.key))
        return skiedRuns.skiedKeys(in: areaId).filter { knownKeys.contains($0) }.count
    }

    public func toggleRunSkied(_ runKey: String) {
        guard let areaId = activeArea?.id else { return }
        skiedRuns.toggleManual(areaId: areaId, runKey: runKey)
        Task { await refreshSkiedRunsSource() }
    }

    public func toggleSkiedRunFilter(_ filter: SkiedRunFilter) {
        skiedRunFilter = (skiedRunFilter == filter) ? .all : filter
    }

    public var filteredRuns: [RunSummary] {
        var list = runs
        if let hex = colorFilterHex {
            list = list.filter { $0.colorHex == hex }
        }
        switch skiedRunFilter {
        case .all:
            break
        case .skied:
            list = list.filter { isRunSkied($0.key) }
        case .todo:
            list = list.filter { !isRunSkied($0.key) }
        }
        return list
    }

    /// Relevante plekken voor het tabblad Plekken (hotels & liftstations blijven wél vindbaar via zoeken).
    public var browsablePlaces: [Poi] {
        pois.filter { $0.kind != "station" && $0.kind != "lodging" }
    }

    public var filteredPlaces: [Poi] {
        guard let filter = placeFilter else { return browsablePlaces }
        return pois.filter { filter.matches($0) }
    }

    public func toggleColorFilter(_ hex: String) {
        colorFilterHex = (colorFilterHex == hex) ? nil : hex
    }

    public func togglePlaceFilter(_ filter: PlaceFilter) {
        placeFilter = (placeFilter == filter) ? nil : filter
    }

    public func selectRun(_ run: RunSummary) {
        isSearchActive = false
        searchQuery = ""
        selectedKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
        if run.midpoint.count >= 2 {
            issueCamera(.flyTo(lon: run.midpoint[0], lat: run.midpoint[1], zoom: 14.2, animated: true))
        }
        selectedTab = .map
        sheetDetent = .medium
        navPath = [.run(key: run.key)]
        isMapSheetPresented = true
    }

    /// Profielstatistieken van een piste (DEM vooraf laden), gedeeld via de cache.
    public func loadRunProfile(_ run: RunSummary) async -> ProfileStats? {
        guard let core, let areaId = activeArea?.id else { return nil }
        return await runProfiles.profile(runKey: run.key, areaId: areaId) { [weak self] in
            guard let self else { return nil }
            if let meta = try? await core.runMeta(key: run.key) {
                if let bbox = meta.bounds, bbox.count == 4 {
                    _ = await self.dem.preloadTiles(for: bbox, maxConcurrent: 4)
                }
            } else if let area = self.activeArea {
                _ = await self.dem.preloadTiles(for: area.b, maxConcurrent: 4)
            }
            let elev = self.dem.syncElevationProvider()
            return try? await core.profileStatsForRun(runKey: run.key, downhill: true, elevation: elev)
        }
    }

    /// Speelt de vulling van een piste af; de laatste aanvraag wint.
    public func playRunFill(for run: RunSummary, animated: Bool) async {
        runFillRequestKey = run.key
        // Nieuwe keuze: de oude vulling stopt meteen en de nieuwe piste wordt al benadrukt terwijl het profiel laadt.
        if runHighlightKey != run.key {
            runFill.clear()
            runFillStart = nil
            runHighlightKey = nil
        }
        runFillFocusSelKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
        let stats = await loadRunProfile(run)
        guard runFillRequestKey == run.key else { return }
        guard let stats else {
            clearRunFill()
            return
        }
        if run.props.isArea {
            // Een vlak heeft geen lijn om langs te vullen (het profiel loopt rond de omtrek). Wel dimmen
            // en het label bij het hoogste punt, net als bij de andere pistes.
            guard let top = RunFillGeometry.highestPoint(series: stats.series) else {
                clearRunFill()
                return
            }
            runFill.clear()
            runFillFocusSelKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
            runFillStart = top
            runHighlightKey = run.key
            return
        }
        guard RunFillGeometry.frame(series: stats.series, progress: 1) != nil else {
            clearRunFill()
            return
        }
        runFillFocusSelKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
        runFillStart = stats.series.points.first
        runHighlightKey = run.key
        runFill.play(key: run.key, series: stats.series, colorHex: run.colorHex, animated: animated)
    }

    public func clearRunFill() {
        runFillRequestKey = nil
        runFillFocusSelKey = nil
        runFillStart = nil
        runHighlightKey = nil
        runFill.clear()
    }

    public func selectLift(_ lift: LiftSummary) {
        if runPicker != nil { closeRunPicker() }
        isSearchActive = false
        searchQuery = ""
        selectedKey = lift.props.selKey ?? activeArea.map { "\($0.id)|\(lift.id)" } ?? lift.id
        if lift.midpoint.count >= 2 {
            issueCamera(.flyTo(lon: lift.midpoint[0], lat: lift.midpoint[1], zoom: 14.2, animated: true))
        }
        selectedTab = .map
        sheetDetent = .medium
        navPath = [.lift(id: lift.id)]
        isMapSheetPresented = true
    }

    public func selectPoi(_ poi: Poi) {
        if runPicker != nil { closeRunPicker() }
        isSearchActive = false
        searchQuery = ""
        selectedKey = nil
        selectedPoiCache = poi
        issueCamera(.flyTo(lon: poi.lon, lat: poi.lat, zoom: 15.0, animated: true))
        selectedTab = .map
        sheetDetent = .medium
        navPath = [.poi(id: poi.id)]
        isMapSheetPresented = true
    }

    public func focusMapPoint(lon: Double, lat: Double, zoom: Double = 15.0) {
        selectedTab = .map
        isMapSheetPresented = false
        issueCamera(.flyTo(lon: lon, lat: lat, zoom: zoom, animated: true))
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

    public func routeToMeeting(_ meet: FamilyMeet) async {
        await routeToFamilyPoint(lon: meet.lon, lat: meet.lat, area: meet.area) {
            guard let current = self.family.state?.meet, current.isToday,
                  current.meetingId == meet.meetingId, current.ts == meet.ts,
                  current.lon == meet.lon, current.lat == meet.lat else { return nil }
            return RouteEndpoint(label: meet.name, lon: meet.lon, lat: meet.lat)
        }
    }

    func routeToMember(_ id: String) async {
        guard let member = family.state?.members.first(where: { $0.id == id }),
              let pos = FamilyProximity.fresh(member.pos, at: Date()) else {
            family.actionError = "Geen recente positie. Ververs de groep en probeer opnieuw."
            return
        }
        await routeToFamilyPoint(lon: pos.lon, lat: pos.lat, area: nil) {
            guard let current = self.family.state?.members.first(where: { $0.id == id }),
                  let fresh = FamilyProximity.fresh(current.pos, at: Date()),
                  let area = self.activeArea, Self.bbox(area.b, contains: fresh.lon, fresh.lat) else { return nil }
            let measured = Date(timeIntervalSince1970: fresh.ts / 1000)
            var endpoint = RouteEndpoint(label: current.name, lon: fresh.lon, lat: fresh.lat)
            endpoint.familyMeasurement = measured
            return endpoint
        }
    }

    private func routeToFamilyPoint(lon: Double, lat: Double, area: String?,
                                    destination: () -> RouteEndpoint?) async {
        let session = family.membershipSession
        let target = area.flatMap { areasById[$0] }
            ?? activeArea.flatMap { Self.bbox($0.b, contains: lon, lat) ? $0 : nil }
            ?? areas.first { Self.bbox($0.b, contains: lon, lat) }
        guard let target else {
            family.actionError = "Geen skigebied gevonden voor dit punt. Bekijk de positie op de kaart."
            return
        }
        if activeArea?.id != target.id || errorMessage != nil {
            openArea(target)
        } else {
            selectedTab = .map
        }
        await activeLoadTask?.value
        guard selectedTab == .map, activeArea?.id == target.id, errorMessage == nil else { return }
        let coordinate = await location.requestCurrentLocation()
        guard selectedTab == .map, activeArea?.id == target.id else { return }
        guard session == family.membershipSession, !family.isLeaving, let endpoint = destination() else {
            selectedTab = .family
            family.actionError = "De bestemming is gewijzigd of verouderd. Controleer de groep en probeer opnieuw."
            return
        }
        routeDraft.from = nil
        let start = coordinate.map { RouteEndpoint(label: "Mijn locatie", lon: $0.longitude, lat: $0.latitude) }
        openRoute(to: endpoint, from: start)
    }

    public func openRoute(to: RouteEndpoint? = nil, from: RouteEndpoint? = nil) {
        if runPicker != nil { closeRunPicker() }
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
        selectedTab = .map
        sheetDetent = .medium
        navPath = [.route]
        isMapSheetPresented = true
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
        routeDraft.outcome = nil
        mapSources.routeLinesJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.routePointsJSON = MapSourcesSnapshot.emptyGeoJSON
        mapSources.routeRev += 1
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
        case "missing-elevation": return "Hoogtes ontbreken. Vul de offline kaart aan en probeer opnieuw."
        case "difficulty": return "Geen route gevonden binnen dit niveau. Kies een ander begin- of eindpunt."
        case "start-far", "too-far-from": return "Het beginpunt ligt te ver van de pistes en liften."
        case "end-far", "too-far-to": return "De bestemming ligt te ver van de pistes en liften."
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
        whereAmIResult = nil
        let requestedArea = activeArea?.id
        isLocatingWhereAmI = true
        whereAmIError = nil
        defer { isLocatingWhereAmI = false }

        guard let coord = await location.requestCurrentLocation() else {
            whereAmIError = "Geen nauwkeurige GPS-positie. Ga naar buiten en controleer je locatietoestemming."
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
            let whereText = desc ?? String(format: "op %.5f, %.5f", coord.latitude, coord.longitude)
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
            guard requestedArea == activeArea?.id else { return }
            whereAmIResult = WhereAmIResult(text: sentence, shareURL: url, lon: coord.longitude, lat: coord.latitude)
        }
    }

    // MARK: - Weer & sneeuwbericht (#6)

    public func openWeather() {
        guard activeArea != nil else { return }
        selectedTab = .map
        sheetDetent = .large
        navPath = [.weather]
        isMapSheetPresented = true
    }

    public func refreshActiveWeather(force: Bool = true) {
        guard let area = activeArea else { return }
        loadWeatherForActiveArea(area, forceRefresh: force)
    }

    private func loadWeatherForActiveArea(_ area: SkiArea, forceRefresh: Bool) {
        weatherTask?.cancel()
        isLoadingWeather = true
        weatherTask = Task { [weak self] in
            guard let self else { return }
            let fetched = await self.weatherStore.weather(for: area, forceRefresh: forceRefresh)
            if Task.isCancelled || self.activeArea?.id != area.id { return }
            self.activeWeather = fetched
            self.isLoadingWeather = false
        }
    }

    // MARK: - Offline, Bewaard, Skidag, Live Activity (#2/#3/#10) & Familie

    public func openOffline() {
        isSearchActive = false
        selectedTab = .map
        sheetDetent = .medium
        navPath = [.offline]
        isMapSheetPresented = true
    }

    public func openSaved() {
        isSearchActive = false
        isMapSheetPresented = false
        selectedTab = .saved
    }

    public func saveActiveAreaOffline() {
        guard let area = activeArea else { return }
        saveAreaOffline(area)
    }

    public func saveAreaOffline(_ area: SkiArea) {
        guard let core else { return }
        Task {
            await offline.saveArea(area, core: core, areaStore: areaStore, placeStore: placeStore, demStore: dem)
            await refreshDownloadedPlaces(area, core: core)
        }
    }

    public func retryActiveAreaOfflineMissing() {
        guard let area = activeArea, let core else { return }
        Task {
            await offline.retryMissing(area, core: core, areaStore: areaStore, placeStore: placeStore, demStore: dem)
            await refreshDownloadedPlaces(area, core: core)
        }
    }

    private func refreshDownloadedPlaces(_ area: SkiArea, core: SkiCore) async {
        guard activeArea?.id == area.id, offline.record(for: area.id)?.placesOk == true,
              offline.errorByArea[area.id] == nil else { return }
        let downloaded = await placeStore.loadPlacesResult(area: area, core: core)
        guard activeArea?.id == area.id, downloaded.saved else { return }
        let known = Set(pois.map(\.id))
        let extra = downloaded.pois.filter { !known.contains($0.id) }
        guard !extra.isEmpty else { return }
        pois = Self.sortPlaces(pois + extra)
        await refreshPlacesSource()
        if !searchQuery.isEmpty { updateSearch(query: searchQuery) }
    }

    public func removeActiveAreaOffline() {
        guard let area = activeArea else { return }
        removeAreaOffline(area.id)
    }

    public func removeAreaOffline(_ areaId: String) {
        Task {
            await offline.removeArea(areaId)
        }
    }

    public func openTrack() {
        isSearchActive = false
        isMapSheetPresented = false
        selectedTab = .track
    }

    @discardableResult
    public func startSkiDay(askNotifications: Bool = true) async -> TrackStartOutcome {
        let outcome = await track.start(areaId: activeArea?.id, askNotifications: askNotifications && family.creds != nil)
        if outcome == .started {
            pauseReminder.cancel()
            watchLink.publish(force: true)
            watchLink.startWorkout()
            showTrackOnMap = true
            viewingTrackDate = TrackAnalyzer.todayDateString()
            syncTrackOverlay()
            let areaName = activeArea?.n ?? resolvedTrackAreaName()
            liveActivity.start(
                areaName: areaName,
                state: makeLiveActivityState(isRecording: true),
                date: TrackAnalyzer.todayDateString(),
                durationSeconds: Int(track.liveStats.effectiveDurationSeconds.rounded())
            )
        }
        return outcome
    }

    /// De opname blijft bestaan, maar er komt niets bij het spoor en er gaat geen positie naar de familie.
    public func pauseSkiDay() {
        guard track.isRecording, !track.isPaused else { return }
        track.pause()
        family.endPositionSession()
        pauseReminder.begin(askPermission: track.foreground)
        syncAfterPauseChange()
    }

    public func resumeSkiDay() {
        guard track.isRecording, track.isPaused else { return }
        track.resume()
        // Na middernacht rondt de recorder de oude skidag af in plaats van te hervatten.
        guard track.isRecording else { return }
        pauseReminder.cancel()
        syncAfterPauseChange()
    }

    private func syncAfterPauseChange() {
        noteFinishedRun()
        watchLink.publish(force: true)
        syncLiveActivityAndWidget(force: true)
    }

    public func stopSkiDay() {
        pauseReminder.cancel()
        track.prepareToStop()
        announceRecords(finished: true)
        let finalState = makeLiveActivityState(isRecording: false)
        let areaName = activeArea?.n ?? resolvedTrackAreaName()
        let date = track.liveDate
        let duration = Int(track.liveStats.effectiveDurationSeconds.rounded())
        family.endPositionSession()
        track.stop()
        watchLink.publish(force: true)
        liveActivity.stop(areaName: areaName, finalState: finalState, date: date, durationSeconds: duration)
    }

    /// Meldt een verbroken record zodra de afdaling voorbij is, ook met de iPhone in je zak.
    private func announceRecords(finished: Bool = false) {
        guard track.isRecording, track.summariesReady, finished || !SkiRecords.isSkiing(track.liveStats) else { return }
        let date = TrackAnalyzer.todayDateString(track.startedAt ?? Date())
        recordNotifier.announce(SkiRecords.broken(on: date, days: track.daySummaries.values))
    }

    /// Hoeveel pistes van een gebied zijn afgevinkt. Vraagt niets op en werkt daarom na `matchSegments`.
    func areaProgress(_ areaId: String) async -> (skied: Int, total: Int)? {
        if areaRunKeys[areaId] == nil, let core, let json = areaDataCache[areaId] {
            let shape = await areaStore.loadAreaShapeJSON(areaId: areaId, localOnly: true)
            areaRunKeys[areaId] = (try? await core.runKeys(areaDataJSON: json, shapeJSON: shape)).map { Set($0) }
        }
        guard let keys = areaRunKeys[areaId], !keys.isEmpty else { return nil }
        return (skiedRuns.skiedKeys(in: areaId).filter { keys.contains($0) }.count, keys.count)
    }

    var isOnRun: Bool {
        track.isRecording && !track.isPaused && WatchFigures.skiing(track.liveStats, now: Date())
    }

    /// Zoekt na elke afdaling één keer de piste erbij, ook met het scherm uit. Waar als er net een afdaling klaar is.
    @discardableResult
    func noteFinishedRun() -> Bool {
        guard track.isRecording, !isOnRun, let run = track.liveStats.runs.last,
              run.endT - finishedRunEnd > 60_000 else { return false }
        finishedRunEnd = run.endT
        scheduleTrackMatching()
        return true
    }

    private func handleTrackStatsChanged() {
        watchLink.publish(force: noteFinishedRun())
        announceRecords()
        if track.isRecording && !track.foreground {
            syncLiveActivityAndWidget(force: false)
            return
        }
        if showTrackOnMap || track.isRecording {
            if viewingTrackDate == nil || viewingTrackDate == track.liveDate || track.isRecording {
                syncTrackOverlay()
            }
        }
        scheduleTrackMatching()
        syncLiveActivityAndWidget(force: false)
    }

    /// Importeert één of meer `.slopes`-, `.gpx`- of `.zip`-bestanden naar de skidag-geschiedenis.
    public func importTrackFiles(_ urls: [URL], openTrackTab: Bool = false) async {
        guard !urls.isEmpty else { return }
        if openTrackTab {
            selectedTab = .track
        }
        isImportingTracks = true
        importErrorMessage = nil
        defer { isImportingTracks = false }

        // Lees alle bestanden direct (met security-scoped toegang waar nodig) en parseer daarna buiten de hoofdthread.
        let parseOutcome: (days: [ImportedSkiDay], failed: [String], firstError: String?) = await Task.detached(priority: .userInitiated) {
            var allDays: [ImportedSkiDay] = []
            var failedNames: [String] = []
            var firstMessage: String?

            for url in urls {
                guard let item = TrackImportParser.readFiles(from: [url]).first else { continue }
                switch item.result {
                case .failure(let error):
                    failedNames.append(item.fileName)
                    if firstMessage == nil {
                        firstMessage = error.localizedDescription
                    }
                case .success(let data):
                    do {
                        let parsed = try TrackImportParser.parse(data: data, fileName: item.fileName)
                        allDays.append(contentsOf: parsed)
                    } catch {
                        failedNames.append(item.fileName)
                        if firstMessage == nil {
                            firstMessage = error.localizedDescription
                        }
                    }
                }
            }
            return (allDays, failedNames, firstMessage)
        }.value

        guard !parseOutcome.days.isEmpty else {
            importErrorMessage = parseOutcome.firstError
                ?? "Kon geen skidagen vinden in de gekozen bestanden."
            return
        }

        let summary = await track.importDays(parseOutcome.days) { [weak self] pt in
            guard let self, let core = self.core else { return nil }
            if let nearest = try? await core.nearestArea(lon: pt.lon, lat: pt.lat),
               nearest.inside || nearest.km < 12 {
                return nearest.area.id
            }
            return nil
        }

        if !summary.failedFiles.isEmpty && summary.importedDates.isEmpty {
            importErrorMessage = track.isRecording
                ? "Stop eerst je opname en probeer de import opnieuw."
                : "Kon de skidag niet veilig bewaren. Controleer het bestand en de vrije opslagruimte."
            return
        }
        var message = summary.headlineMessage
        if !parseOutcome.failed.isEmpty || !summary.failedFiles.isEmpty {
            let count = parseOutcome.failed.count + summary.failedFiles.count
            message += count == 1 ? " (1 bestand overgeslagen)" : " (\(count) bestanden overgeslagen)"
        }
        importBannerMessage = message

        // Open bij een enkelvoudige import direct het dagoverzicht zodat kaart, stats en pistes meteen zichtbaar zijn.
        if summary.importedDates.count == 1,
           let onlyDate = summary.importedDates.first,
           (openTrackTab || summary.addedDays == 1) {
            trackNavigationPath = [onlyDate]
        }
    }

    /// Herkent pistes en liften voor een willekeurige opgenomen of geïmporteerde dag en vinkt herkende pistes af.
    public func matchSegments(for dayData: TrackDayData) async -> (areaId: String?, matches: [String: TrackSegmentMatch]) {
        guard let core else { return (dayData.areaId, [:]) }
        let segments = dayData.stats.timelineSegments
        let pts = dayData.stats.points
        let samplePoint: TrackPoint? = pts.isEmpty ? nil : pts[pts.count / 2]

        var area: SkiArea? = dayData.areaId.flatMap { areasById[$0] }
        if area == nil, let pt = samplePoint {
            if let nearest = try? await core.nearestArea(lon: pt.lon, lat: pt.lat), nearest.inside || nearest.km < 12 {
                area = nearest.area
                track.persistAreaId(nearest.area.id, for: dayData.date)
            } else if let first = pts.first,
                      let nearest = try? await core.nearestArea(lon: first.lon, lat: first.lat),
                      nearest.inside || nearest.km < 12 {
                area = nearest.area
                track.persistAreaId(nearest.area.id, for: dayData.date)
            }
        }
        guard !segments.isEmpty else {
            return (area?.id ?? dayData.areaId, [:])
        }

        let payloads = segments.map { seg in
            TrackSegmentInputPayload(
                id: seg.id,
                kind: seg.kind.rawValue,
                coords: TrackAnalyzer.sampledCoords(for: seg, in: dayData.stats.points, maxPoints: 20)
            )
        }

        var matchedAreaId: String?
        var results: [TrackSegmentMatch] = []

        if let active = activeArea,
           !isLoadingArea,
           (area == nil || area?.id == active.id) {
            matchedAreaId = active.id
            results = (try? await core.matchTrackSegments(payloads)) ?? []
        } else if let area {
            matchedAreaId = area.id
            let dataJSON: String?
            if let cached = areaDataCache[area.id] {
                dataJSON = cached
            } else if let loaded = try? await areaStore.loadAreaData(areaId: area.id, preferCache: true) {
                rememberAreaData(area.id, loaded.dataJSON)
                dataJSON = loaded.dataJSON
            } else {
                dataJSON = nil
            }
            if let dataJSON {
                results = (try? await core.matchTrackSegments(
                    areaDataJSON: dataJSON,
                    convention: area.rc,
                    segments: payloads
                )) ?? []
            }
        }

        if let matchedAreaId {
            var addedAny = false
            for m in results where m.kind == "run" && m.confidence >= 0.45 {
                if skiedRuns.markAutoDetected(areaId: matchedAreaId, runKey: m.key, segmentId: m.segmentId, date: dayData.date) {
                    addedAny = true
                }
            }
            if addedAny && matchedAreaId == activeArea?.id {
                await refreshSkiedRunsSource()
            }
        }

        let dict = Dictionary(uniqueKeysWithValues: results.map { ($0.segmentId, $0) })
        return (matchedAreaId ?? area?.id ?? dayData.areaId, dict)
    }

    public func scheduleTrackMatching() {
        let segments = track.liveStats.timelineSegments
        guard !segments.isEmpty else {
            trackMatches = [:]
            lastMatchedSignature = ""
            return
        }
        let today = track.liveDate
        let targetAreaId = track.liveAreaId ?? activeArea?.id ?? ""
        let sig = "\(today)|\(targetAreaId)|\(segments.map(\.id).joined(separator: ","))|\(activeArea?.id ?? "")"
        guard sig != lastMatchedSignature else { return }
        lastMatchedSignature = sig

        let snapshot = TrackDayData(
            date: today,
            areaId: track.liveAreaId,
            points: track.livePoints,
            stats: track.liveStats
        )

        trackMatchTask?.cancel()
        trackMatchTask = Task { [weak self] in
            guard let self else { return }
            self.isMatchingTrack = true
            defer { self.isMatchingTrack = false }

            let (_, dict) = await self.matchSegments(for: snapshot)
            if Task.isCancelled { return }
            let lastRun = self.track.liveStats.runs.last?.id ?? ""
            let known = WatchFigures.piste(self.trackMatches[lastRun])
            self.trackMatches = dict
            // Op de achtergrond telt elke gedwongen verversing van de widget mee voor het dagbudget van iOS.
            self.syncLiveActivityAndWidget(force: self.track.foreground || !self.track.isRecording)
            if self.track.isRecording, !self.isOnRun, WatchFigures.piste(dict[lastRun]) != known {
                self.watchLink.publish(force: true)
            }
        }
    }

    /// Toont het volledige GPS-spoor van een opgenomen of geïmporteerde dag op de Skikaart-pistekaart (met pistekleuren/liften of snelheidsverloop).
    public func showRecordedDayOnMap(
        dayData: TrackDayData,
        matches: [String: TrackSegmentMatch] = [:],
        colorMode: TrackColorMode? = nil,
        resolvedAreaId: String? = nil
    ) {
        showTrackOnMap = true
        viewingTrackDate = dayData.date
        viewingTrackData = dayData
        viewingTrackMatches = matches
        if let colorMode {
            mapTrackColorMode = colorMode
        }
        applyStyledTrackGeoJSON(for: dayData, matches: matches)
        isSearchActive = false
        selectedTab = .map

        let targetAreaId = resolvedAreaId ?? dayData.areaId
        if let targetAreaId, let area = areasById[targetAreaId], activeArea?.id != area.id {
            openArea(area, fitCamera: false, presentSheet: false)
        } else {
            isMapSheetPresented = false
        }

        if let bbox = TrackAnalyzer.bounds(for: dayData.stats.points) {
            issueCamera(.fitBounds(bbox, animated: true))
        }
    }

    /// Springt vanuit een dagoverzicht direct naar een gegroepeerde piste of lift op de kaart (met het gekleurde dagspoor aan).
    public func showMatchedItemOnMap(
        match: TrackSegmentMatch,
        dayData: TrackDayData,
        matches: [String: TrackSegmentMatch] = [:],
        colorMode: TrackColorMode? = nil,
        resolvedAreaId: String? = nil
    ) {
        showTrackOnMap = true
        viewingTrackDate = dayData.date
        viewingTrackData = dayData
        viewingTrackMatches = matches
        if let colorMode {
            mapTrackColorMode = colorMode
        }
        applyStyledTrackGeoJSON(for: dayData, matches: matches)
        isSearchActive = false
        selectedTab = .map

        let targetAreaId = resolvedAreaId ?? dayData.areaId
        if let targetAreaId, let area = areasById[targetAreaId], activeArea?.id != area.id {
            openArea(area, fitCamera: false, presentSheet: false)
            Task { [weak self] in
                await self?.activeLoadTask?.value
                self?.focusMatchedItem(match)
            }
            return
        }
        focusMatchedItem(match)
    }

    /// Springt vanuit de skidag-tijdlijn direct naar het betreffende segment of de herkende piste/lift op de kaart.
    public func showTrackSegmentOnMap(
        _ segment: TrackSegment,
        in dayData: TrackDayData? = nil,
        match: TrackSegmentMatch?,
        matches: [String: TrackSegmentMatch] = [:],
        colorMode: TrackColorMode? = nil,
        resolvedAreaId: String? = nil
    ) {
        showTrackOnMap = true
        if let colorMode {
            mapTrackColorMode = colorMode
        }
        if let dayData {
            viewingTrackDate = dayData.date
            viewingTrackData = dayData
            viewingTrackMatches = matches
            applyStyledTrackGeoJSON(for: dayData, matches: matches)
        } else {
            viewingTrackDate = track.selectedDate
            viewingTrackData = nil
            viewingTrackMatches = [:]
            syncTrackOverlay()
        }
        isSearchActive = false
        selectedTab = .map

        let targetAreaId = resolvedAreaId ?? dayData?.areaId ?? track.selectedDayAreaId
        if let match {
            if let targetAreaId, let area = areasById[targetAreaId], activeArea?.id != area.id {
                openArea(area, fitCamera: false, presentSheet: false)
                Task { [weak self] in
                    await self?.activeLoadTask?.value
                    self?.focusMatchedItem(match)
                }
                return
            }
            if focusMatchedItem(match) {
                return
            }
        }

        isMapSheetPresented = false
        let pts = dayData?.stats.points ?? track.stats.points
        if let bbox = TrackAnalyzer.bounds(for: segment, in: pts) {
            issueCamera(.fitBounds(bbox, animated: true))
        }
    }

    @discardableResult
    private func focusMatchedItem(_ match: TrackSegmentMatch) -> Bool {
        if match.kind == "run", let run = runs.first(where: { $0.key == match.key }) {
            selectRun(run)
            return true
        }
        if match.kind == "lift", let lift = lifts.first(where: { $0.id == match.key }) {
            selectLift(lift)
            return true
        }
        isMapSheetPresented = false
        if let bbox = match.bounds, bbox.count == 4 {
            issueCamera(.fitBounds(bbox, animated: true))
            return true
        }
        if match.midpoint.count >= 2 {
            issueCamera(.flyTo(lon: match.midpoint[0], lat: match.midpoint[1], zoom: 14.5, animated: true))
            return true
        }
        return false
    }

    private func resolvedTrackAreaName() -> String {
        if let id = track.liveAreaId ?? track.selectedDayAreaId, let area = areasById[id] {
            return area.n
        }
        return activeArea?.n ?? "Skikaart"
    }

    private func latestTrackActivityLabel() -> String? {
        guard let lastSeg = track.liveStats.timelineSegments.last else { return nil }
        if let match = trackMatches[lastSeg.id] {
            if match.kind == "lift" {
                return "\(match.name) ↑"
            }
            guard let title = PisteFormat.matched(name: match.name, ref: match.ref) else { return match.name }
            return [match.ref, title].contains(match.name) ? title : "\(title) · \(match.name)"
        }
        return lastSeg.kind == .lift ? "In de lift ↑" : "Afdaling \(track.liveStats.runs.count)"
    }

    private func makeLiveActivityState(isRecording: Bool) -> SkiDayActivityAttributes.ContentState {
        let s = track.liveStats
        let paused = isRecording ? track.pausedAt : nil
        let start = track.clockStart
            ?? s.startT.map { Date(timeIntervalSince1970: $0 / 1000.0) }
            ?? Date()
        return SkiDayActivityAttributes.ContentState(
            startedAt: start,
            isRecording: isRecording,
            runCount: s.runs.count,
            liftCount: s.lifts.count,
            skiMeters: s.skiMeters,
            totalMeters: s.totalMeters,
            verticalMeters: Int(s.vertical.rounded()),
            topSpeedKmh: Int((s.effectiveTopSpeed * 3.6).rounded()),
            currentSpeedKmh: isRecording && paused == nil ? Int((s.currentSpeed * 3.6).rounded()) : 0,
            currentAltitude: track.livePoints.last?.alt.map { Int($0.rounded()) },
            lastActivityLabel: isRecording && paused == nil && track.latestFix == nil ? SkiDayActivityAttributes.waitingForGPS : latestTrackActivityLabel(),
            pausedAt: paused
        )
    }

    /// Zet de laatste cijfers op de widget en in de Live Activity als je de app verlaat.
    func refreshLiveSurfaces() {
        guard track.isRecording else { return }
        syncLiveActivityAndWidget(force: true)
    }

    private func syncLiveActivityAndWidget(force: Bool) {
        let areaName = activeArea?.n ?? resolvedTrackAreaName()
        let today = track.liveDate
        if track.isRecording {
            liveActivity.update(
                areaName: areaName,
                state: makeLiveActivityState(isRecording: true),
                date: today,
                durationSeconds: Int(track.liveStats.effectiveDurationSeconds.rounded()),
                force: force
            )
        } else {
            liveActivity.syncIdleSnapshot(
                date: today,
                areaName: areaName,
                stats: track.liveStats,
                lastActivityLabel: latestTrackActivityLabel()
            )
        }
    }

    private func applyTrackGeoJSON(_ geo: String) {
        if mapSources.trackJSON != geo {
            mapSources.trackJSON = geo
            mapSources.trackRev += 1
        }
    }

    private func applyStyledTrackGeoJSON(for dayData: TrackDayData, matches: [String: TrackSegmentMatch]) {
        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: dayData.stats)
        let geo = TrackVisualization.styledGeoJSON(
            points: dayData.stats.points,
            segments: dayData.stats.timelineSegments,
            matches: matches,
            mode: mapTrackColorMode,
            maxKmh: maxKmh,
            dark: isDarkMode
        )
        applyTrackGeoJSON(geo)
    }

    public func syncTrackOverlay() {
        if !track.isRecording, let dayData = viewingTrackData {
            applyStyledTrackGeoJSON(for: dayData, matches: viewingTrackMatches)
            return
        }
        let activeStats = track.isRecording ? track.liveStats : track.stats
        let matches = track.isRecording || track.selectedDate == track.liveDate ? trackMatches : [:]
        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: activeStats)
        let geo = TrackVisualization.styledGeoJSON(
            points: activeStats.points,
            segments: activeStats.timelineSegments,
            matches: matches,
            mode: mapTrackColorMode,
            maxKmh: maxKmh,
            dark: isDarkMode
        )
        applyTrackGeoJSON(geo)
    }

    public func clearTrackOverlay() {
        applyTrackGeoJSON(MapSourcesSnapshot.emptyGeoJSON)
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
        isMapSheetPresented = false
        if let code {
            family.pendingInviteCode = code
        }
        selectedTab = .family
    }

    public func openRun3D(run: RunSummary, fly: Bool) {
        guard let area = activeArea else { return }
        let title = !run.props.name.isEmpty
            ? run.props.name
            : (!run.props.ref.isEmpty ? "Piste \(run.props.ref)" : "Piste")
        active3D = Run3DPresentation(areaId: area.id, group: run.key, title: title, fly: fly)
    }

    public func onNavPathChanged() {
        if navPath.isEmpty, runPicker != nil, activeMapSheet == .area {
            closeRunPicker()
        }
        let keepsSelection = navPath.contains {
            if case .run = $0 { return true }
            if case .lift = $0 { return true }
            return false
        }
        if !keepsSelection, runPicker == nil {
            if selectedKey != nil { selectedKey = nil }
            clearProfileCursor()
        }
        let hasRun = navPath.contains {
            if case .run = $0 { return true }
            return false
        }
        if !hasRun, runPicker == nil { clearRunFill() }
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
            if !areaId.isEmpty, areaId != activeArea?.id, let other = areasById[areaId] {
                openArea(other, fitCamera: false, presentSheet: false)
                Task { [weak self] in
                    await self?.activeLoadTask?.value
                    if let match = self?.runs.first(where: { $0.key == group || $0.props.group == group }) {
                        self?.openRunPicker(match, replayFill: true, recenter: true)
                    }
                }
                return
            }
            if let match = runs.first(where: { $0.key == group || $0.props.group == group }) {
                openRunPicker(match, replayFill: true, recenter: true)
            }
        case let .lift(areaId, id):
            if !areaId.isEmpty, areaId != activeArea?.id, let other = areasById[areaId] {
                openArea(other, fitCamera: false)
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
        case let .poi(areaId, id):
            if let match = poi(byId: id) {
                selectPoi(match)
                return
            }
            if !areaId.isEmpty, areaId != activeArea?.id, let other = areasById[areaId] {
                openArea(other, fitCamera: false)
                Task { [weak self] in
                    await self?.activeLoadTask?.value
                    await self?.placesTask?.value
                    if let match = self?.poi(byId: id) {
                        self?.selectPoi(match)
                    }
                }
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

    // MARK: - Deep links, Universal Links (#10) & `-skikaartStart`

    public func handleDeepLink(_ raw: String) async {
        // 1. Gedeelde weblinks & Universal Links (https://ski-app.skikaart.workers.dev/#...)
        if let url = URL(string: raw),
           (url.scheme == "https" || url.scheme == "http"),
           let fragment = url.fragment, !fragment.isEmpty {
            await handleSharedFragment(fragment)
            return
        }
        if raw.contains("#"), let hashRange = raw.range(of: "#") {
            let fragment = String(raw[hashRange.upperBound...])
            if !fragment.isEmpty {
                await handleSharedFragment(fragment)
                return
            }
        }

        // 2. Native skikaart://-schema en `-skikaartStart`-argumenten
        let stripped = raw
            .replacingOccurrences(of: "skikaart://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = stripped.split(separator: "/").map(String.init)
        guard let head = parts.first else { return }

        switch head {
        case "zoek":
            openSearch(focus: false)
        case "bewaard":
            openSaved()
        case "lagen":
            selectedTab = .map
            isMapSheetPresented = false
            isMapLayersPresented = true
        case "gebied":
            guard parts.count >= 2 else { return }
            let areaId = parts[1]
            if let found = areas.first(where: { $0.id == areaId }) {
                openArea(found, animated: false)
                if parts.count >= 3 {
                    await activeLoadTask?.value
                    let sub = parts[2]
                    if sub == "zoek" {
                        openSearch(focus: false)
                    } else if sub == "weer" {
                        openWeather()
                    } else if sub == "piste", parts.count >= 4 {
                        let key = parts[3].removingPercentEncoding ?? parts[3]
                        if let run = runs.first(where: { $0.key == key || $0.props.ref == key }) {
                            selectRun(run)
                        }
                    } else if sub == "pistekiezer", parts.count >= 4 {
                        let key = parts[3].removingPercentEncoding ?? parts[3]
                        if let run = runs.first(where: { $0.key == key || $0.props.ref == key }) {
                            openRunPicker(run, replayFill: true)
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
        case "kaart":
            // kaart/<lat>,<lon>,<zoom>[/3d]: kaartbeeld zonder gebied te openen (ook voor schermafdrukken).
            guard parts.count >= 2 else { return }
            let nums = parts[1].split(separator: ",").compactMap { Double($0) }
            guard nums.count >= 2 else { return }
            selectedTab = .map
            isMapSheetPresented = false
            issueCamera(.flyTo(lon: nums[1], lat: nums[0], zoom: nums.count >= 3 ? nums[2] : 13, animated: false))
            if parts.count >= 3, parts[2] == "3d" {
                try? await Task.sleep(for: .seconds(4))
                openMap3D()
            }
        case "skidag":
            // Een externe link mag nooit een opname en daarmee live delen starten.
            #if targetEnvironment(simulator)
            if raw == "skidag/start" { _ = await startSkiDay(askNotifications: false) }
            #endif
            openTrack()
        case "familie":
            let code = parts.count >= 2 ? parts[1].uppercased() : nil
            openFamily(code: code)
        default:
            break
        }
    }

    private func handleSharedFragment(_ fragment: String) async {
        // Familie-uitnodigingslink (#familie=K7P-4QX)
        let queryItems = URLComponents(string: "https://x/?\(fragment)")?.queryItems ?? []
        if let famCode = queryItems.first(where: { $0.name == "familie" })?.value, !famCode.isEmpty {
            openFamily(code: FamilyClient.normalizeCode(famCode))
            return
        }

        guard let core, let shared = try? await core.parseShared(hash: fragment) else { return }
        if let areaId = shared.area, let found = areasById[areaId] {
            openArea(found, animated: false)
            await activeLoadTask?.value
        }

        switch shared.kind {
        case "route":
            if let from = shared.from, let to = shared.to {
                if let max = shared.max {
                    routeDraft.max = max
                }
                openRoute(
                    to: RouteEndpoint(label: to.name, lon: to.lon, lat: to.lat),
                    from: RouteEndpoint(label: from.name, lon: from.lon, lat: from.lat)
                )
            }
        case "plek", "waar", "ontmoet":
            if let lon = shared.lon, let lat = shared.lat {
                let name = shared.name ?? "Gedeelde plek"
                let sharedPoi = Poi(
                    id: "shared:\(String(format: "%.5f", lon)),\(String(format: "%.5f", lat))",
                    name: shared.time.map { "\(name) (\($0))" } ?? name,
                    kind: shared.kind == "ontmoet" ? "viewpoint" : "place",
                    lon: lon,
                    lat: lat,
                    ele: nil,
                    onSlope: true,
                    near: shared.kind == "ontmoet" ? "Gedeeld ontmoetingspunt" : "Gedeelde locatie"
                )
                selectPoi(sharedPoi)
            }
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

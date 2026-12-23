import Foundation
import JavaScriptCore

public typealias ElevationProvider = @Sendable (Double, Double) -> Double

public enum SkiCoreError: Error, Sendable, LocalizedError {
    case missingBundleResource
    case failedToCreateContext
    case missingCoreGlobal
    case jsException(method: String, message: String)
    case invalidResult(method: String)
    case asyncDidNotSettle(method: String)
    case bridgeSetupFailed

    public var errorDescription: String? {
        switch self {
        case .missingBundleResource:
            return "SkiCore.js niet gevonden in de app-bundel."
        case .failedToCreateContext:
            return "Kon geen JavaScriptCore-context aanmaken."
        case .missingCoreGlobal:
            return "globalThis.SkiCore ontbreekt na laden van SkiCore.js."
        case let .jsException(method, message):
            return "JavaScript-fout in \(method): \(message)"
        case let .invalidResult(method):
            return "Ongeldig resultaat van SkiCore.\(method)."
        case let .asyncDidNotSettle(method):
            return "Asynchrone SkiCore-aanroep \(method) leverde geen resultaat op."
        case .bridgeSetupFailed:
            return "Kon callback-brug naar JavaScriptCore niet aanmaken."
        }
    }
}

/// Synchronisatie-doosje uitsluitend gebruikt binnen één synchrone actor-aanroep op JSContext.
private final class SyncBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) {
        self.value = value
    }
}

/// Thread-veilige brug naar `shared/` (gebundeld als `SkiCore.js`) via Apple's JavaScriptCore.
public actor SkiCore {
    private let context: JSContext
    private let coreObject: JSValue
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "SkiCore", withExtension: "js") else {
            throw SkiCoreError.missingBundleResource
        }
        let script = try String(contentsOf: url, encoding: .utf8)
        guard let ctx = JSContext() else {
            throw SkiCoreError.failedToCreateContext
        }
        ctx.evaluateScript(script)
        if let ex = ctx.exception {
            let message = ex.toString() ?? "Onbekende JS-fout"
            ctx.exception = nil
            throw SkiCoreError.jsException(method: "init", message: message)
        }
        guard let core = ctx.objectForKeyedSubscript("SkiCore"), !core.isUndefined, !core.isNull else {
            throw SkiCoreError.missingCoreGlobal
        }
        self.context = ctx
        self.coreObject = core
    }

    // MARK: - Gebiedenindex & zoeken

    @discardableResult
    public func loadAreas(json: String) throws -> Int {
        let value = try invoke("loadAreas", [json])
        return Int(value.toInt32())
    }

    public func searchAreas(query: String, limit: Int = 20) throws -> [SkiArea] {
        try invokeJSON("searchAreas", [query, limit])
    }

    public func nearestArea(lon: Double, lat: Double) throws -> NearestAreaMatch? {
        try invokeJSON("nearestArea", [lon, lat])
    }

    public func nearbyAreas(areaId: String, limit: Int = 6, maxKm: Double = 25) throws -> [SkiArea] {
        try invokeJSON("nearbyAreas", [areaId, limit, maxKm])
    }

    public func areasInView(bbox: [Double], limit: Int = 10, excludeId: String? = nil) throws -> [SkiArea] {
        let bboxJson = try encodeJSON(bbox)
        let excl: Any = excludeId ?? NSNull()
        return try invokeJSON("areasInView", [bboxJson, limit, excl])
    }

    public func countryName(code: String) throws -> String {
        try invokeString("countryName", [code])
    }

    public func areaPlace(area: SkiArea) throws -> String {
        try invokeString("areaPlace", [try encodeJSON(area)])
    }

    public func composition(area: SkiArea) throws -> [CompositionSegment] {
        try invokeJSON("composition", [try encodeJSON(area)])
    }

    // MARK: - Gebied laden & lijsten

    public func loadArea(
        id: String,
        dataJson: String,
        shapeJson: String? = nil,
        convention: RunConvention
    ) throws -> AreaLoadSummary {
        let shapeArg: Any = shapeJson ?? NSNull()
        return try invokeJSON("loadArea", [id, dataJson, shapeArg, convention.rawValue])
    }

    public func listedRuns() throws -> [RunSummary] {
        try invokeJSON("listedRuns", [])
    }

    public func listedLifts() throws -> [LiftSummary] {
        try invokeJSON("listedLifts", [])
    }

    public func filterRuns(query: String) throws -> [RunSummary] {
        try invokeJSON("filterRuns", [query])
    }

    public func filterLifts(query: String) throws -> [LiftSummary] {
        try invokeJSON("filterLifts", [query])
    }

    // MARK: - Hoogteprofiel & routeplanner

    public func profileStatsForRun(
        runKey: String,
        downhill: Bool = true,
        elevation: @escaping ElevationProvider
    ) throws -> ProfileStats? {
        let keyJson = try encodeJSON(runKey)
        let argsJson = "[\(keyJson),\(downhill ? "true" : "false")]"
        return try invokeAsyncJSON("profileStatsForRun", argsJson: argsJson, elevation: elevation)
    }

    public func profileStatsForLift(
        liftId: String,
        elevation: @escaping ElevationProvider
    ) throws -> ProfileStats? {
        let idJson = try encodeJSON(liftId)
        return try invokeAsyncJSON("profileStatsForLift", argsJson: "[\(idJson)]", elevation: elevation)
    }

    public func runStartEndpoint(
        runKey: String,
        elevation: @escaping ElevationProvider
    ) throws -> RouteEndpoint? {
        let keyJson = try encodeJSON(runKey)
        return try invokeAsyncJSON("runStartEndpoint", argsJson: "[\(keyJson)]", elevation: elevation)
    }

    public func liftBottomEndpoint(
        liftId: String,
        elevation: @escaping ElevationProvider
    ) throws -> RouteEndpoint? {
        let idJson = try encodeJSON(liftId)
        return try invokeAsyncJSON("liftBottomEndpoint", argsJson: "[\(idJson)]", elevation: elevation)
    }

    public func describeNearCurrentArea(
        lon: Double,
        lat: Double,
        elevation: @escaping ElevationProvider
    ) throws -> String? {
        let argsJson = try encodeJSON([lon, lat])
        return try invokeAsyncJSON("describeNearCurrentArea", argsJson: argsJson, elevation: elevation)
    }

    public func planRoute(
        from: RouteEndpoint,
        to: RouteEndpoint,
        max: MaxDifficulty = .all,
        elevation: @escaping ElevationProvider
    ) throws -> RoutePlanOutcome {
        let fromJson = try encodeJSON(from)
        let toJson = try encodeJSON(to)
        let maxJson = try encodeJSON(max.rawValue)
        return try invokeAsyncJSON("planRoute", argsJson: "[\(fromJson),\(toJson),\(maxJson)]", elevation: elevation)
    }

    // MARK: - Plekken (POIs)

    public func poisFromTile(data: Data, z: Int, x: Int, y: Int) throws -> [Poi] {
        try invokeJSON("poisFromTileBase64", [data.base64EncodedString(), z, x, y])
    }

    public func dedupePois(_ pois: [Poi]) throws -> [Poi] {
        try invokeJSON("dedupePois", [try encodeJSON(pois)])
    }

    public func annotatePois(_ pois: [Poi], maxMeters: Double = 150) throws -> [Poi] {
        try invokeJSON("annotatePois", [try encodeJSON(pois), maxMeters])
    }

    public func searchPois(
        _ pois: [Poi],
        query: String,
        limit: Int = 40,
        fromLon: Double? = nil,
        fromLat: Double? = nil
    ) throws -> [Poi] {
        let lonArg: Any = fromLon ?? NSNull()
        let latArg: Any = fromLat ?? NSNull()
        return try invokeJSON("searchPois", [try encodeJSON(pois), query, limit, lonArg, latArg])
    }

    // MARK: - Kaartstijl, GeoJSON, offline & hulpfuncties

    public func nativeBaseStyleJSON() throws -> String {
        try invokeString("nativeBaseStyle", [])
    }

    public func fullNativeMapStyleJSON(convention: RunConvention, dark: Bool = false) throws -> String {
        try invokeString("fullNativeMapStyle", [convention.rawValue, dark])
    }

    public func areaPoiTiles(
        bbox: [Double],
        centerLon: Double,
        centerLat: Double,
        zoom: Int = 14,
        maxTiles: Int = 160,
        areaJSON: String = ""
    ) throws -> PoiTilePlan {
        let bboxJson = try encodeJSON(bbox)
        return try invokeJSON("areaPoiTiles", [bboxJson, centerLon, centerLat, zoom, maxTiles, areaJSON])
    }

    public func loadMergedAreas(
        entriesJson: String,
        primaryAreaId: String,
        primaryShapeJson: String? = nil,
        convention: RunConvention
    ) throws -> AreaLoadSummary {
        struct MergedResponse: Decodable {
            let summary: AreaLoadSummary
        }
        let shapeArg: Any = primaryShapeJson ?? NSNull()
        let resp: MergedResponse = try invokeJSON("loadMergedAreas", [entriesJson, primaryAreaId, shapeArg, convention.rawValue])
        return resp.summary
    }

    public func clearLoadedArea() throws {
        _ = try invoke("clearLoadedArea", [])
    }

    public func runsGeoJSON() throws -> String {
        try invokeString("runsGeoJSON", [])
    }

    public func skiedRunsGeoJSON(keys: [String]) throws -> String {
        try invokeString("skiedRunsGeoJSON", [try encodeJSON(keys)])
    }

    public func matchTrackSegments(_ segments: [TrackSegmentInputPayload]) throws -> [TrackSegmentMatch] {
        try invokeJSON("matchTrackSegments", [try encodeJSON(segments)])
    }

    public func matchTrackSegments(
        areaDataJSON: String,
        convention: RunConvention,
        segments: [TrackSegmentInputPayload]
    ) throws -> [TrackSegmentMatch] {
        try invokeJSON("matchTrackSegmentsWithAreaData", [areaDataJSON, convention.rawValue, try encodeJSON(segments)])
    }

    /// Sleutels van de pistes in de lijst van een gebied (raakt de geladen gebiedsstatus niet).
    public func runKeys(areaDataJSON: String, shapeJSON: String?) throws -> [String] {
        try invokeJSON("runKeysWithAreaData", [areaDataJSON, shapeJSON ?? NSNull()])
    }

    public func liftsGeoJSON() throws -> String {
        try invokeString("liftsGeoJSON", [])
    }

    public func stationsGeoJSON() throws -> String {
        try invokeString("stationsGeoJSON", [])
    }

    public func worldAreasGeoJSON(hiddenAreaId: String? = nil) throws -> String {
        let arg: Any = hiddenAreaId ?? NSNull()
        return try invokeString("worldAreasGeoJSON", [arg])
    }

    public func placesGeoJSON(_ pois: [Poi], areaId: String? = nil) throws -> String {
        let areaArg: Any = areaId ?? NSNull()
        return try invokeString("placesGeoJSON", [try encodeJSON(pois), areaArg])
    }

    /// Pistes, liften en stations van meerdere gebieden als kaartbronnen (raakt de geladen gebiedsstatus niet).
    public func mergedAreasGeoJSON(entriesJson: String) throws -> MergedSkiGeoJSON {
        try invokeJSON("mergedAreasGeoJSON", [entriesJson])
    }

    public func formatDistance(_ meters: Double) throws -> String {
        try invokeString("formatDistance", [meters])
    }

    public func formatKm(_ value: Double) throws -> String {
        try invokeString("formatKm", [value])
    }

    public func formatMeters(_ meters: Double) throws -> String {
        try invokeString("formatMeters", [meters])
    }

    public func formatMinutes(_ minutes: Double) throws -> String {
        try invokeString("formatMinutes", [minutes])
    }

    public func skiLayersBySourceJSON(convention: RunConvention) throws -> String {
        try invokeString("skiLayersBySource", [convention.rawValue])
    }

    public func worldAreaLayersJSON() throws -> String {
        try invokeString("worldAreaLayers", [])
    }

    public func tileRange(bbox: [Double], zoom: Int) throws -> [[Int]] {
        try invokeJSON("tileRange", [try encodeJSON(bbox), zoom])
    }

    public func demTileURLTemplate() throws -> String {
        try invokeString("demTileUrl", [])
    }

    public func demZoom() throws -> Int {
        Int((try invoke("demZoom", [])).toInt32())
    }

    public func difficultyStyle(_ difficulty: String, convention: RunConvention) throws -> DifficultyStyleInfo {
        try invokeJSON("difficultyStyle", [difficulty, convention.rawValue])
    }

    public func liftTypeLabel(_ liftType: String, occupancy: Int? = nil) throws -> String {
        let occArg: Any = occupancy ?? NSNull()
        return try invokeString("liftTypeLabel", [liftType, occArg])
    }

    public func colorBounds(areaId: String, color: String) throws -> [Double]? {
        try invokeJSON("colorBounds", [areaId, color])
    }

    public func runMeta(key: String) throws -> RunMeta? {
        try invokeJSON("runMeta", [key])
    }

    public func liftBounds(id: String) throws -> [Double]? {
        try invokeJSON("liftBounds", [id])
    }

    public func poiKindLabel(_ kind: String) throws -> String {
        try invokeString("poiKindLabel", [kind])
    }

    public func routeGeoJSON(
        outcome: RoutePlanOutcome?,
        activeLegIndex: Int?,
        from: RouteEndpoint?,
        to: RouteEndpoint?,
        convention: RunConvention
    ) throws -> RouteMapGeoJSON {
        let outcomeArg: Any = try outcome.map { try encodeJSON($0) } ?? NSNull()
        let activeArg: Any = activeLegIndex ?? NSNull()
        let fromArg: Any = try from.map { try encodeJSON($0) } ?? NSNull()
        let toArg: Any = try to.map { try encodeJSON($0) } ?? NSNull()
        return try invokeJSON("routeGeoJSON", [outcomeArg, activeArg, fromArg, toArg, convention.rawValue])
    }

    public func steepRunsForSeries(_ series: ProfileSeries) throws -> [SteepRunSegment] {
        try invokeJSON("steepRunsForSeries", [try encodeJSON(series)])
    }

    public func exceedsDifficulty(_ difficulty: String, max: MaxDifficulty) throws -> Bool {
        (try invoke("exceedsDifficulty", [difficulty, max.rawValue])).toBool()
    }

    public func formatPercent(_ value: Double) throws -> String {
        try invokeString("formatPercent", [value])
    }

    public func formatCount(_ value: Double) throws -> String {
        try invokeString("formatCount", [value])
    }

    public func distanceMeters(lon1: Double, lat1: Double, lon2: Double, lat2: Double) throws -> Double {
        (try invoke("distanceMeters", [lon1, lat1, lon2, lat2])).toDouble()
    }

    public func sharedLink(base: String, payload: SharedPayload) throws -> String {
        try invokeString("sharedLink", [base, try encodeJSON(payload)])
    }

    public func parseShared(hash: String) throws -> SharedPayload? {
        try invokeJSON("parseShared", [hash])
    }

    // MARK: - Interne aanroephulpen

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let str = String(data: data, encoding: .utf8) else {
            throw SkiCoreError.invalidResult(method: "encodeJSON")
        }
        return str
    }

    private func invoke(_ method: String, _ args: [Any]) throws -> JSValue {
        context.exception = nil
        guard let result = coreObject.invokeMethod(method, withArguments: args) else {
            throw SkiCoreError.invalidResult(method: method)
        }
        if let ex = context.exception {
            let message = ex.toString() ?? "Onbekende JS-fout"
            context.exception = nil
            throw SkiCoreError.jsException(method: method, message: message)
        }
        return result
    }

    private func invokeString(_ method: String, _ args: [Any]) throws -> String {
        let value = try invoke(method, args)
        guard value.isString, let str = value.toString() else {
            throw SkiCoreError.invalidResult(method: method)
        }
        return str
    }

    private func invokeJSON<T: Decodable>(_ method: String, _ args: [Any], as type: T.Type = T.self) throws -> T {
        let json = try invokeString(method, args)
        guard let data = json.data(using: .utf8) else {
            throw SkiCoreError.invalidResult(method: method)
        }
        return try decoder.decode(type, from: data)
    }

    private func invokeAsyncJSON<T: Decodable>(
        _ method: String,
        argsJson: String,
        elevation: @escaping ElevationProvider,
        as type: T.Type = T.self
    ) throws -> T {
        let resultBox = SyncBox<String?>(nil)
        let errorBox = SyncBox<String?>(nil)

        let elevBlock: @convention(block) (Double, Double) -> Double = { lon, lat in
            elevation(lon, lat)
        }
        let onResolve: @convention(block) (String) -> Void = { json in
            resultBox.value = json
        }
        let onReject: @convention(block) (String) -> Void = { message in
            errorBox.value = message
        }

        guard
            let elevJS = JSValue(object: elevBlock, in: context),
            let resolveJS = JSValue(object: onResolve, in: context),
            let rejectJS = JSValue(object: onReject, in: context)
        else {
            throw SkiCoreError.bridgeSetupFailed
        }

        _ = try invoke("callAsync", [method, argsJson, elevJS, resolveJS, rejectJS])
        // Extra microtask-checkpoint zodat beloftes gegarandeerd afgewerkt zijn.
        context.evaluateScript("void 0")
        if let ex = context.exception {
            let message = ex.toString() ?? "Onbekende JS-fout"
            context.exception = nil
            throw SkiCoreError.jsException(method: method, message: message)
        }

        if let err = errorBox.value {
            throw SkiCoreError.jsException(method: method, message: err)
        }
        guard let json = resultBox.value, let data = json.data(using: .utf8) else {
            throw SkiCoreError.asyncDidNotSettle(method: method)
        }
        return try decoder.decode(type, from: data)
    }
}

import Foundation
import Testing
@testable import Skikaart

private final class TestBundleToken {}

private struct MiniFixture: Decodable {
    let areas: [SkiArea]
    let pois: [Poi]
}

private struct GoldenOutput: Decodable {
    struct CompositionKey: Decodable, Equatable {
        let key: String
        let km: Double
    }
    struct ProfileSummary: Decodable, Equatable {
        let length: Double
        let top: Double
        let bottom: Double
        let vertical: Double
        let avgGradient: Double
        let pointCount: Int
    }
    struct RouteSummary: Decodable, Equatable {
        let ok: Bool
        let seconds: Double
        let legKinds: [String]
        let hardest: String?
    }

    let loadedAreaCount: Int
    let searchIschgl: [String]
    let nearestAreaId: String?
    let nearby: [String]
    let placeText: String
    let compositionKeys: [CompositionKey]
    let loadSummary: AreaLoadSummary
    let runKeys: [String]
    let liftIds: [String]
    let filteredRedRuns: [String]
    let filteredLifts: [String]
    let profile14: ProfileSummary
    let start14: RouteEndpoint
    let bottomA1: RouteEndpoint
    let routeAll: RouteSummary
    let routeDownEasy: RouteSummary
    let annotatedOnSlopeIds: [String]
    let searchedPoiIds: [String]
    let sharedLink: String
    let parsedLink: SharedPayload
    let baseStyleHasContours: Bool
    let baseStyleLayerCount: Int
    let diffBlue: DifficultyStyleInfo
    let liftLabel: String
    let tiles12Count: Int
}

private func roundValue(_ value: Double, digits: Int) -> Double {
    let factor = pow(10.0, Double(digits))
    return (value * factor).rounded() / factor
}

@Sendable
private func syntheticElevation(_ lon: Double, _ lat: Double) -> Double {
    1500.0 + (lat - 47.0) * 40_000.0
}

@Suite("SkiCore gouden testen")
struct SkiCoreTests {
    @Test("JavaScriptCore levert exact dezelfde uitkomsten als Vitest")
    func matchesGoldenOutput() async throws {
        let testBundle = Bundle(for: TestBundleToken.self)
        let fixtureURL = try #require(testBundle.url(forResource: "mini-area", withExtension: "json"))
        let goldenURL = try #require(testBundle.url(forResource: "golden", withExtension: "json"))

        let fixtureData = try Data(contentsOf: fixtureURL)
        let goldenData = try Data(contentsOf: goldenURL)

        let fixture = try JSONDecoder().decode(MiniFixture.self, from: fixtureData)
        let golden = try JSONDecoder().decode(GoldenOutput.self, from: goldenData)

        // Haal de ruwe JSON-objecten voor areas en areaData rechtstreeks uit mini-area.json.
        let rawRoot = try #require(try JSONSerialization.jsonObject(with: fixtureData) as? [String: Any])
        let areasJSON = try #require(
            String(data: try JSONSerialization.data(withJSONObject: rawRoot["areas"] as Any), encoding: .utf8)
        )
        let areaDataJSON = try #require(
            String(data: try JSONSerialization.data(withJSONObject: rawRoot["areaData"] as Any), encoding: .utf8)
        )

        let core = try SkiCore(bundle: .main)

        // Gebiedenindex & zoeken
        let loadedAreaCount = try await core.loadAreas(json: areasJSON)
        #expect(loadedAreaCount == golden.loadedAreaCount)

        let searchIschgl = try await core.searchAreas(query: "ischgl", limit: 10).map(\.id)
        #expect(searchIschgl == golden.searchIschgl)

        let nearest = try await core.nearestArea(lon: 10.295, lat: 47.008)
        #expect(nearest?.area.id == golden.nearestAreaId)

        let nearby = try await core.nearbyAreas(areaId: "ischgl-mini", limit: 6, maxKm: 25).map(\.id)
        #expect(nearby == golden.nearby)

        let placeText = try await core.areaPlace(area: fixture.areas[0])
        #expect(placeText == golden.placeText)

        let comp = try await core.composition(area: fixture.areas[0]).map {
            GoldenOutput.CompositionKey(key: $0.key, km: $0.km)
        }
        #expect(comp == golden.compositionKeys)

        // Gebied laden & lijsten
        let loadSummary = try await core.loadArea(id: "ischgl-mini", dataJson: areaDataJSON, convention: .europe)
        #expect(loadSummary == golden.loadSummary)

        let runKeys = try await core.listedRuns().map(\.key)
        #expect(runKeys == golden.runKeys)

        let liftIds = try await core.listedLifts().map(\.id)
        #expect(liftIds == golden.liftIds)

        let filteredRedRuns = try await core.filterRuns(query: "rood").map(\.key)
        #expect(filteredRedRuns == golden.filteredRedRuns)

        let filteredLifts = try await core.filterLifts(query: "flimjoch").map(\.id)
        #expect(filteredLifts == golden.filteredLifts)

        // Asynchrone hoogteprofielen & endpoints via synchrone elevatiecallback
        let profile14 = try #require(
            try await core.profileStatsForRun(runKey: "14", downhill: true, elevation: syntheticElevation)
        )
        #expect(roundValue(profile14.length, digits: 2) == golden.profile14.length)
        #expect(roundValue(profile14.top, digits: 2) == golden.profile14.top)
        #expect(roundValue(profile14.bottom, digits: 2) == golden.profile14.bottom)
        #expect(roundValue(profile14.vertical, digits: 2) == golden.profile14.vertical)
        #expect(roundValue(profile14.avgGradient, digits: 2) == golden.profile14.avgGradient)
        #expect(profile14.series.distances.count == golden.profile14.pointCount)

        let start14 = try #require(try await core.runStartEndpoint(runKey: "14", elevation: syntheticElevation))
        #expect(start14 == golden.start14)

        let bottomA1 = try #require(try await core.liftBottomEndpoint(liftId: "l-a1", elevation: syntheticElevation))
        #expect(bottomA1 == golden.bottomA1)

        // Routeplanner (omhoog met liften + omlaag met voorkeur 'easy')
        let routeAll = try await core.planRoute(
            from: RouteEndpoint(label: "Dalstation", lon: 10.29, lat: 47.0),
            to: RouteEndpoint(label: "Pardatschgrat", lon: 10.302, lat: 47.02),
            max: .all,
            elevation: syntheticElevation
        )
        #expect(routeAll.ok == golden.routeAll.ok)
        #expect(roundValue(routeAll.result?.seconds ?? 0, digits: 1) == golden.routeAll.seconds)
        #expect((routeAll.legs ?? []).map(\.kind) == golden.routeAll.legKinds)

        let routeDownEasy = try await core.planRoute(
            from: RouteEndpoint(label: "Top", lon: 10.302, lat: 47.02),
            to: RouteEndpoint(label: "Dal", lon: 10.29, lat: 47.0),
            max: .easy,
            elevation: syntheticElevation
        )
        #expect(routeDownEasy.ok == golden.routeDownEasy.ok)
        #expect(roundValue(routeDownEasy.result?.seconds ?? 0, digits: 1) == golden.routeDownEasy.seconds)
        #expect((routeDownEasy.legs ?? []).map(\.kind) == golden.routeDownEasy.legKinds)
        #expect(routeDownEasy.legs?.first(where: { $0.kind == "ski" })?.hardest == golden.routeDownEasy.hardest)

        // Plekken (POIs)
        let annotated = try await core.annotatePois(fixture.pois, maxMeters: 150)
        #expect(annotated.filter { $0.onSlope == true }.map(\.id) == golden.annotatedOnSlopeIds)

        let searchedPois = try await core.searchPois(annotated, query: "eten", limit: 10, fromLon: 10.295, fromLat: 47.012)
        #expect(searchedPois.map(\.id) == golden.searchedPoiIds)

        // Delen (URLSearchParams polyfill in JavaScriptCore)
        let link = try await core.sharedLink(
            base: "https://ski-app.skikaart.workers.dev/",
            payload: SharedPayload(
                kind: "ontmoet",
                lon: 10.295,
                lat: 47.012,
                name: "Idalp Restaurant",
                area: "ischgl-mini",
                time: "12:30"
            )
        )
        #expect(link == golden.sharedLink)

        let hashPart = String(link.split(separator: "#", maxSplits: 1).last ?? "")
        let parsed = try #require(try await core.parseShared(hash: hashPart))
        #expect(parsed == golden.parsedLink)

        // Kaartstijl, moeilijkheid, lifttype & offline-tegels
        let styleJSON = try await core.nativeBaseStyleJSON()
        let styleDict = try #require(
            try JSONSerialization.jsonObject(with: Data(styleJSON.utf8)) as? [String: Any]
        )
        let sources = try #require(styleDict["sources"] as? [String: Any])
        let layers = try #require(styleDict["layers"] as? [Any])
        #expect((sources["contours"] != nil) == golden.baseStyleHasContours)
        #expect(layers.count == golden.baseStyleLayerCount)

        let diffBlue = try await core.difficultyStyle("easy", convention: .europe)
        #expect(diffBlue == golden.diffBlue)

        let liftLabel = try await core.liftTypeLabel("chair_lift", occupancy: 8)
        #expect(liftLabel == golden.liftLabel)

        let tiles12 = try await core.tileRange(bbox: fixture.areas[0].b, zoom: 12)
        #expect(tiles12.count == golden.tiles12Count)
    }
}

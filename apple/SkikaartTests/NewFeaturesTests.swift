import Foundation
import Testing
@testable import Skikaart

private final class NewFeaturesBundleToken {}

@Suite("Nieuwe functies: weer, geskiede pistes, spoorherkenning & Live Activity snapshot")
struct NewFeaturesTests {
    @Test("WeatherStore decodeert Open-Meteo top- en dalweer inclusief sneeuwhoogte en 72u-sneeuwval")
    func decodesDualElevationWeather() {
        let summitJSON = """
        {
          "elevation": 2872,
          "current": {
            "temperature_2m": -7.4,
            "weather_code": 73,
            "wind_speed_10m": 24.6,
            "wind_gusts_10m": 42.1,
            "snow_depth": 1.15,
            "snowfall": 1.4
          },
          "daily": {
            "time": ["2026-01-24", "2026-01-25", "2026-01-26", "2026-01-27", "2026-01-28"],
            "weather_code": [73, 71, 2, 0, 3],
            "temperature_2m_max": [-5.0, -4.0, -3.5, -2.0, -4.5],
            "temperature_2m_min": [-12.0, -11.0, -9.5, -8.0, -10.0],
            "snowfall_sum": [12.4, 6.2, 0.0, 0.0, 4.0],
            "wind_speed_10m_max": [32.0, 18.0, 14.0, 10.0, 22.0],
            "precipitation_probability_max": [85, 60, 15, 5, 45]
          }
        }
        """
        let valleyJSON = """
        {
          "elevation": 1377,
          "current": {
            "temperature_2m": 1.2,
            "weather_code": 71,
            "wind_speed_10m": 9.3,
            "snow_depth": 0.42
          },
          "daily": {
            "time": ["2026-01-24", "2026-01-25", "2026-01-26", "2026-01-27", "2026-01-28"],
            "temperature_2m_max": [2.0, 3.0, 4.0, 5.0, 1.5],
            "temperature_2m_min": [-3.0, -2.5, -2.0, -1.0, -4.0]
          }
        }
        """

        let snap = WeatherStore.buildSnapshot(
            areaId: "ischgl",
            summitData: Data(summitJSON.utf8),
            valleyData: Data(valleyJSON.utf8),
            summitElevation: 2872,
            valleyElevation: 1377,
            fetchedAt: 1_770_000_000_000
        )

        #expect(snap != nil)
        #expect(snap?.summitElevation == 2872)
        #expect(snap?.valleyElevation == 1377)
        #expect(snap?.summit.snowDepthCm == 115)
        #expect(snap?.valley?.snowDepthCm == 42)
        #expect(snap?.freshSnow72hCm == 19)
        #expect(snap?.days.count == 5)
        #expect(snap?.days.first?.valleyTempMaxC == 2.0)
        #expect(WMOWeather.label(for: 73) == "Sneeuwval")
        #expect(WMOWeather.symbolName(for: 73) == "snowflake")
    }

    @Test("SkiedRunsStore houdt handmatig afvinken en automatische herkenning zonder dubbeltellen bij")
    @MainActor
    func skiedRunsTrackingAndDeduplication() {
        let store = SkiedRunsStore()
        let area = "test-area-\(UUID().uuidString)"

        #expect(!store.isSkied(areaId: area, runKey: "14"))
        store.toggleManual(areaId: area, runKey: "14", date: "2026-01-24")
        #expect(store.isSkied(areaId: area, runKey: "14"))
        #expect(store.skiedCount(in: area) == 1)

        // Zelfde GPS-segment telt maar 1x bij
        let firstAuto = store.markAutoDetected(areaId: area, runKey: "14", segmentId: "run-0-10", date: "2026-01-24")
        let duplicateAuto = store.markAutoDetected(areaId: area, runKey: "14", segmentId: "run-0-10", date: "2026-01-24")
        #expect(firstAuto)
        #expect(!duplicateAuto)
        #expect(store.record(areaId: area, runKey: "14")?.count == 2)
        #expect(store.record(areaId: area, runKey: "14")?.autoDetected == true)

        // Handmatig wissen verwijdert het record
        store.toggleManual(areaId: area, runKey: "14", date: "2026-01-24")
        #expect(!store.isSkied(areaId: area, runKey: "14"))
        #expect(store.skiedCount(in: area) == 0)
    }

    @Test("SkiCore herkent pistes en liften uit GPS-segmenten en bouwt skied-runs GeoJSON")
    func coreTrackMatchingAndSkiedGeoJSON() async throws {
        let testBundle = Bundle(for: NewFeaturesBundleToken.self)
        let fixtureURL = try #require(testBundle.url(forResource: "mini-area", withExtension: "json"))
        let raw = try Data(contentsOf: fixtureURL)
        let obj = try #require(try JSONSerialization.jsonObject(with: raw) as? [String: Any])
        let areaDataObj = try #require(obj["areaData"])
        let areaDataBytes = try JSONSerialization.data(withJSONObject: areaDataObj)
        let areaDataJSON = try #require(String(data: areaDataBytes, encoding: .utf8))

        let core = try SkiCore(bundle: .main)
        _ = try await core.loadArea(id: "ischgl-mini", dataJson: areaDataJSON, shapeJson: nil, convention: .europe)

        let segments = [
            TrackSegmentInputPayload(
                id: "lift-0-5",
                kind: "lift",
                coords: [[10.2901, 47.0002], [10.2925, 47.0061], [10.2949, 47.0119]]
            ),
            TrackSegmentInputPayload(
                id: "run-6-12",
                kind: "run",
                coords: [[10.3019, 47.0198], [10.2991, 47.0161], [10.2952, 47.0122]]
            ),
        ]
        let matches = try await core.matchTrackSegments(segments)
        #expect(matches.count == 2)
        #expect(matches.first(where: { $0.segmentId == "lift-0-5" })?.name == "Silvrettabahn")
        #expect(matches.first(where: { $0.segmentId == "run-6-12" })?.key == "14")
        #expect(matches.first(where: { $0.segmentId == "run-6-12" })?.colorHex == "#d8283a")

        let skiedGeo = try await core.skiedRunsGeoJSON(keys: ["14", "1"])
        #expect(skiedGeo.contains("\"FeatureCollection\""))
        #expect(skiedGeo.contains("\"key\":\"14\""))
    }

    @Test("SharedSkiDaySnapshot serialiseert en formatteert afstand netjes voor de widget")
    func sharedWidgetSnapshotRoundTrip() throws {
        let snap = SharedSkiDaySnapshot(
            date: "2026-01-24",
            areaName: "Ischgl",
            isRecording: true,
            startedAt: Date(timeIntervalSince1970: 1_770_000_000),
            runCount: 5,
            liftCount: 6,
            skiMeters: 14_360,
            totalMeters: 18_900,
            verticalMeters: 2650,
            topSpeedKmh: 61,
            durationSeconds: 5400,
            lastActivityLabel: "Piste 14 · Pardatschgrat"
        )
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(SharedSkiDaySnapshot.self, from: data)
        #expect(decoded == snap)
        #expect(decoded.formattedDistance == "14,4 km")

        // Vlakke opname (0 skiMeters) valt netjes terug op totalMeters
        let flat = SharedSkiDaySnapshot(
            date: "2026-12-03",
            areaName: "Skikaart",
            isRecording: false,
            runCount: 0,
            liftCount: 0,
            skiMeters: 0,
            totalMeters: 4_820,
            verticalMeters: 0,
            topSpeedKmh: 62,
            durationSeconds: 720
        )
        #expect(flat.displayMeters == 4_820)
        #expect(flat.formattedDistance == "4,8 km")

        // Live Activity ContentState ondersteunt isRecording=false zonder fouten
        let stoppedState = SkiDayActivityAttributes.ContentState(
            startedAt: Date(timeIntervalSince1970: 1_770_000_000),
            isRecording: false,
            runCount: 0,
            liftCount: 0,
            skiMeters: 0,
            totalMeters: 4_820,
            verticalMeters: 0,
            topSpeedKmh: 62,
            currentSpeedKmh: 0
        )
        let encodedState = try JSONEncoder().encode(stoppedState)
        let decodedState = try JSONDecoder().decode(SkiDayActivityAttributes.ContentState.self, from: encodedState)
        #expect(decodedState.isRecording == false)
        #expect(decodedState.displayMeters == 4_820)
        #expect(decodedState.pausedAt == nil)

        // Een gepauzeerde skidag blijft gepauzeerd op het toegangsscherm en in de widget.
        var pausedState = stoppedState
        pausedState.isRecording = true
        pausedState.pausedAt = Date(timeIntervalSince1970: 1_770_004_560)
        #expect(try JSONDecoder().decode(SkiDayActivityAttributes.ContentState.self, from: JSONEncoder().encode(pausedState)) == pausedState)
        #expect(SkiClock.text(pausedState.pausedAt!.timeIntervalSince(pausedState.startedAt)) == "1:16:00")
        #expect(SkiClock.text(25) == "0:25")
        #expect(SkiClock.text(727) == "12:07")
        #expect(SkiClock.text(-3) == "0:00")
    }

    @Test("LiftProps.duration is in minuten en rondt af met minimaal 1 min")
    func liftDurationIsInMinutes() {
        func makeLift(duration: Double?) -> LiftProps {
            LiftProps(
                kind: "lift",
                id: "l-1",
                liftType: "gondola",
                name: "Isskogelbahn",
                ref: "",
                label: "Isskogelbahn",
                occupancy: 8,
                capacity: 2400,
                duration: duration,
                heating: false,
                bubble: false,
                detachable: true,
                outside: nil,
                area: nil,
                selKey: nil
            )
        }

        #expect(makeLift(duration: 8.0).durationMinutes == 8)
        #expect(makeLift(duration: 7.6).durationMinutes == 8)
        #expect(makeLift(duration: 0.4).durationMinutes == 1)
        #expect(makeLift(duration: 0.0).durationMinutes == nil)
        #expect(makeLift(duration: nil).durationMinutes == nil)
    }
}

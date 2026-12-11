import Foundation
import Testing
@testable import Skikaart

@Suite("RunFillGeometry")
struct RunFillGeometryTests {
    /// Reeks A: een stuk, vier punten.
    private let seriesA = ProfileSeries(
        points: [[0, 0], [0, 1], [0, 2], [0, 3]],
        distances: [0, 100, 200, 300],
        heights: [2000, 1900, 1800, 1700],
        gradients: [0, 0, 0, 0],
        breaks: []
    )

    /// Reeks B: twee stukken, gesplitst bij index 2.
    private let seriesB = ProfileSeries(
        points: [[0, 0], [0, 1], [5, 0], [5, 1]],
        distances: [0, 100, 100, 200],
        heights: [2000, 1900, 1850, 1750],
        gradients: [0, 0, 0, 0],
        breaks: [2]
    )

    private func features(_ json: String) throws -> [[String: Any]] {
        let data = Data(json.utf8)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["features"] as? [[String: Any]])
    }

    private func properties(_ feature: [String: Any]) -> [String: Any] {
        feature["properties"] as? [String: Any] ?? [:]
    }

    private func geometryType(_ feature: [String: Any]) -> String? {
        (feature["geometry"] as? [String: Any])?["type"] as? String
    }

    @Test func progressZero() throws {
        let frame = try #require(RunFillGeometry.frame(series: seriesA, progress: 0))
        #expect(frame.lines.isEmpty)
        #expect(frame.head == nil)
        #expect(frame.altitude == 2000)
        #expect(frame.distance == 0)
        #expect(frame.start == [0, 0])
    }

    @Test func progressHalf() throws {
        let frame = try #require(RunFillGeometry.frame(series: seriesA, progress: 0.5))
        #expect(frame.lines == [[[0, 0], [0, 1], [0, 1.5]]])
        #expect(frame.head == [0, 1.5])
        #expect(frame.altitude == 1850)
        #expect(frame.distance == 150)
    }

    @Test func progressFull() throws {
        let frame = try #require(RunFillGeometry.frame(series: seriesA, progress: 1))
        #expect(frame.lines == [seriesA.points])
        #expect(frame.head == nil)
        #expect(frame.altitude == 1700)
        #expect(frame.distance == 300)
    }

    @Test func clampsProgress() {
        #expect(RunFillGeometry.frame(series: seriesA, progress: -1)
            == RunFillGeometry.frame(series: seriesA, progress: 0))
        #expect(RunFillGeometry.frame(series: seriesA, progress: 2)
            == RunFillGeometry.frame(series: seriesA, progress: 1))
    }

    @Test func multiSegment() throws {
        let frame = try #require(RunFillGeometry.frame(series: seriesB, progress: 0.75))
        #expect(frame.lines == [[[0, 0], [0, 1]], [[5, 0], [5, 0.5]]])
        #expect(frame.altitude == 1800)
    }

    @Test func tooFewPoints() {
        let single = ProfileSeries(
            points: [[0, 0]],
            distances: [0],
            heights: [2000],
            gradients: [0],
            breaks: []
        )
        #expect(RunFillGeometry.frame(series: single, progress: 0.5) == nil)
    }

    @Test func geoJSONFeatures() throws {
        let half = try #require(RunFillGeometry.frame(series: seriesA, progress: 0.5))
        let items = try features(RunFillGeometry.geoJSON(half, colorHex: "#d8363b"))
        let lines = items.filter { geometryType($0) == "LineString" }
        #expect(lines.count == 1)
        #expect(properties(lines[0])["color"] as? String == "#d8363b")
        let roles = items
            .filter { geometryType($0) == "Point" }
            .compactMap { properties($0)["role"] as? String }
        #expect(roles.sorted() == ["head", "start"])

        let full = try #require(RunFillGeometry.frame(series: seriesA, progress: 1))
        let fullItems = try features(RunFillGeometry.geoJSON(full, colorHex: "#d8363b"))
        let fullRoles = fullItems
            .filter { geometryType($0) == "Point" }
            .compactMap { properties($0)["role"] as? String }
        #expect(fullRoles == ["start"])
    }

    @Test func emptyGeoJSONMatchesSnapshot() {
        #expect(RunFillGeometry.emptyGeoJSON == MapSourcesSnapshot.emptyGeoJSON)
    }

    @Test func easing() {
        #expect(RunFillGeometry.easeInOut(0) == 0)
        #expect(RunFillGeometry.easeInOut(0.5) == 0.5)
        #expect(RunFillGeometry.easeInOut(1) == 1)
        #expect(RunFillGeometry.easeInOut(0.25) == 0.125)
    }

    @Test("Hoogste punt: label-anker voor een piste als vlak")
    func highestPoint() {
        let ring = ProfileSeries(
            points: [[0, 0], [1, 0], [1, 1], [0, 1]],
            distances: [0, 100, 200, 300],
            heights: [1800, 1950, 2010, 1900],
            gradients: [0, 0, 0, 0],
            breaks: []
        )
        #expect(RunFillGeometry.highestPoint(series: ring) == [1, 1])
        #expect(RunFillGeometry.highestPoint(series: seriesA) == [0, 0])
        let empty = ProfileSeries(points: [], distances: [], heights: [], gradients: [], breaks: [])
        #expect(RunFillGeometry.highestPoint(series: empty) == nil)
    }

    @Test("Starthoogte: begin van een lijn, hoogste punt van een vlak")
    func startAltitude() {
        let ring = ProfileSeries(
            points: [[0, 0], [1, 0], [1, 1], [0, 1]],
            distances: [0, 100, 200, 300],
            heights: [1800, 1950, 2010, 1900],
            gradients: [0, 0, 0, 0],
            breaks: []
        )
        #expect(RunFillGeometry.startAltitude(series: ring, isArea: true) == 2010)
        #expect(RunFillGeometry.startAltitude(series: ring, isArea: false) == 1800)
        #expect(RunFillGeometry.startAltitude(series: seriesA, isArea: false) == 2000)
    }
}

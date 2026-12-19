import CoreLocation
import Foundation
import Testing
@testable import Skikaart

struct MountainSafetyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fix(age: Double = 0, accuracy: Double = 12.1, vertical: Double = 10) -> CLLocation {
        CLLocation(coordinate: .init(latitude: 47.2281, longitude: 12.1443), altitude: 1535,
                   horizontalAccuracy: accuracy, verticalAccuracy: vertical, timestamp: now.addingTimeInterval(-age))
    }

    @Test func coordinatesAreLatitudeFirstRegardlessOfLocale() throws {
        let p = try #require(RescuePosition(fix(), now: now))
        #expect(p.coordinates == "47.22810, 12.14430")
        #expect(p.accuracy == 13)
        #expect(p.altitude == 1535)
        #expect(RescuePosition(fix(vertical: -1), now: now)?.altitude == nil)
    }

    @Test func rejectUnusableFixes() {
        for bad in [fix(age: 30), fix(age: -8), fix(accuracy: -1), fix(accuracy: 101)] {
            #expect(RescuePosition(bad, now: now) == nil)
        }
    }

    @Test func returnPointSurvivesOnlyForItsOwnArea() throws {
        let p = ReturnPoint(areaID: "arena", label: "Dalstation", lon: 12.1, lat: 47.2)
        let bytes = try JSONEncoder().encode(p)
        #expect(ReturnPoint.read(bytes, for: "arena") == p)
        #expect(ReturnPoint.read(bytes, for: "ander") == nil)
        #expect(ReturnPoint.read(Data(), for: "arena") == nil)
        let invalid = ReturnPoint(areaID: "arena", label: "Verkeerd", lon: 12, lat: 104)
        let bad = try JSONEncoder().encode(invalid)
        #expect(ReturnPoint.read(bad, for: "arena") == nil)
        #expect(p.endpoint.lon == 12.1)
    }
}

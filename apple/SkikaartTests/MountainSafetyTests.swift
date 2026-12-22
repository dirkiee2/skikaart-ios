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

    private func area(_ country: String, _ lon: Double, _ lat: Double) throws -> SkiArea {
        let json = #"{"id":"\#(country)\#(lon)","n":"Test","c":"\#(country)","r":"","l":[],"p":[\#(lon),\#(lat)],"b":[\#(lon - 0.02),\#(lat - 0.02),\#(lon + 0.02),\#(lat + 0.02)],"rc":"e","km":10,"runs":{},"lifts":1,"lt":{}}"#
        return try JSONDecoder().decode(SkiArea.self, from: Data(json.utf8))
    }

    @Test func rescueNumbersFollowTheCountry() throws {
        let areas = try [area("AT", 12.14, 47.22), area("CH", 7.75, 46.02), area("FR", 6.58, 45.30), area("JP", 140.7, 42.86)]
        func numbers(_ lon: Double, _ lat: Double) -> [String] {
            RescueNumber.list(countries: RescueNumber.countries(near: .init(latitude: lat, longitude: lon), areas: areas)).map(\.number)
        }
        #expect(numbers(12.14, 47.22) == ["112", "140"])
        #expect(numbers(7.75, 46.02) == ["112", "1414", "144"])
        #expect(numbers(6.58, 45.30) == ["112"])
        #expect(numbers(140.7, 42.86) == ["119"])
        // Zonder bekend land blijven de alpine nummers bereikbaar.
        #expect(numbers(-30, 0) == ["112", "140", "1414", "144"])
        #expect(RescueNumber.countries(near: nil, areas: areas).isEmpty)
    }

    @Test func borderShowsNumbersOfBothCountries() throws {
        let areas = try [area("AT", 10.29, 46.98), area("CH", 10.36, 46.95)]
        let found = RescueNumber.countries(near: .init(latitude: 46.96, longitude: 10.32), areas: areas)
        #expect(found == ["AT", "CH"])
        #expect(RescueNumber.list(countries: found).map(\.number) == ["112", "140", "1414", "144"])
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

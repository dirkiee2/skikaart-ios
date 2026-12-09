import Foundation
import Testing
@testable import Skikaart

@Suite("Kaartpillen")
struct MapPillTextTests {
    @Test("Gebiedspil: enkelvoud en meervoud")
    func areaSubtitle() {
        #expect(MapPillText.areaSubtitle(runCount: 1) == "1 piste")
        #expect(MapPillText.areaSubtitle(runCount: 5) == "5 pistes")
    }

    @Test("Temperatuur: afgerond, echte min, nooit -0")
    func temperature() {
        #expect(MapPillText.temperature(-3.6) == "\u{2212}4°")
        #expect(MapPillText.temperature(-0.4) == "0°")
        #expect(MapPillText.temperature(2.5) == "3°")
    }

    @Test("Weerpil: tweede regel met topdoogte")
    func weatherSubtitle() {
        #expect(MapPillText.weatherSubtitle(summitElevation: 2750) == "top 2.750 m")
        #expect(MapPillText.weatherSubtitle(summitElevation: nil) == nil)
    }
}

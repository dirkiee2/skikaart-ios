import Foundation
import Testing
@testable import Skikaart

@Suite("Pistetekst")
struct PisteFormatTests {
    @Test("Titel: naam, anders Piste {ref}, anders soort")
    func titles() {
        #expect(PisteFormat.title(name: "Höllenkar", ref: "26", kindLabel: "Afdaling") == "Höllenkar")
        #expect(PisteFormat.title(name: "", ref: "26", kindLabel: "Afdaling") == "Piste 26")
        #expect(PisteFormat.title(name: "", ref: "", kindLabel: "Afdaling") == "Afdaling")
    }

    @Test("Lengte, hoogte en kaartregels in nl_NL")
    func formatting() {
        #expect(PisteFormat.length(612) == "612 m")
        #expect(PisteFormat.length(2100) == "2,1 km")
        #expect(TrackAnalyzer.formatDistance(1840) == "1,8 km")
        #expect(MountainLocalPlanner.formatShortDistance(1840) == "1,8 km")
        #expect(WatchSkiDay.Relative(meters: 1840, direction: "NO").distance == "1,8 km")
        #expect(PisteFormat.altitude(2620.4) == "2.620 m")
        // Ook op een toestel met een andere taal: 24 uur en geen PM.
        let time = Date(timeIntervalSince1970: 1_770_730_000).dutch(date: .omitted, time: .shortened)
        #expect(time.wholeMatch(of: /\d{2}:\d{2}/) != nil, "\(time)")
        #expect(PisteFormat.cardSubtitle(lengthM: 2100, startAltitude: 2620) == "2,1 km · start 2.620 m")
        #expect(PisteFormat.cardSubtitle(lengthM: 1400, startAltitude: nil) == "1,4 km")
        #expect(PisteFormat.startLine(difficulty: "Rood", startAltitude: 2620) == "Rood · start op 2.620 m")
        #expect(PisteFormat.startLine(difficulty: "Rood", startAltitude: nil) == "Rood")
        #expect(PisteFormat.cardAccessibility(name: "Höllenkar", difficulty: "Rood", lengthM: 2100, startAltitude: 2620) == "Höllenkar, Rood, 2,1 km, start op 2.620 m")
    }
}

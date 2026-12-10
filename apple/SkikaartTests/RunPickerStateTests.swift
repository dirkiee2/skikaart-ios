import Foundation
import Testing
@testable import Skikaart

@Suite("Pistekiezer-toestand")
struct RunPickerStateTests {
    /// Posities (lengte, breedte) rond Ischgl; "t" is steeds de aangetikte piste.
    private let positions: [String: [Double]] = [
        "t": [10.30, 47.00],
        "a": [10.29, 47.00],  // west, dichtbij
        "b": [10.27, 47.00],  // west, verder
        "c": [10.31, 47.00],  // oost, dichtbij
        "d": [10.30, 47.02],  // recht noord: telt als oost, verder dan c
    ]

    @Test("Aangetikte piste in het midden: west links, oost rechts, elk op afstand")
    func nearbyWestEast() {
        let state = RunPickerState.make(tapped: "t", filtered: ["a", "b", "c", "d", "t"], positions: positions, filterNotice: "Filter: alleen rood")
        let expected: [String] = ["b", "a", "t", "c", "d"]
        #expect(state.keys == expected)
        #expect(state.selectedKey == "t")
        #expect(state.selectedIndex == 2)
        #expect(state.filterNotice == nil)
    }

    @Test("Lengtegraad telt geschaald op de breedte")
    func longitudeScaledByLatitude() {
        // Op 60° is 0,02° lengte zo ver als 0,01° breedte: "oost" ligt dus dichterbij dan "noord".
        let far: [String: [Double]] = ["t": [10.0, 60.0], "noord": [10.0, 60.015], "oost": [10.02, 60.0]]
        let state = RunPickerState.make(tapped: "t", filtered: ["noord", "oost", "t"], positions: far, filterNotice: nil)
        let expected: [String] = ["t", "oost", "noord"]
        #expect(state.keys == expected)
    }

    @Test("Gelijke afstand: volgorde van de Pistes-tab beslist")
    func tieKeepsListOrder() {
        let tie: [String: [Double]] = ["t": [10.0, 47.0], "x": [10.01, 47.0], "y": [10.01, 47.0]]
        let forward = RunPickerState.make(tapped: "t", filtered: ["x", "y"], positions: tie, filterNotice: nil)
        let backward = RunPickerState.make(tapped: "t", filtered: ["y", "x"], positions: tie, filterNotice: nil)
        let xy: [String] = ["t", "x", "y"]
        let yx: [String] = ["t", "y", "x"]
        #expect(forward.keys == xy)
        #expect(backward.keys == yx)
    }

    @Test("Piste buiten het filter staat toch in het midden, met melding")
    func tappedOutsideFilter() {
        let state = RunPickerState.make(tapped: "t", filtered: ["a", "c"], positions: positions, filterNotice: "Filter: alleen rood")
        let expected: [String] = ["a", "t", "c"]
        #expect(state.keys == expected)
        #expect(state.selectedKey == "t")
        #expect(state.filterNotice == "Filter: alleen rood")
    }

    @Test("Filter laat niets over: alleen de gekozen piste")
    func filterLeavesNothing() {
        let state = RunPickerState.make(tapped: "t", filtered: [], positions: positions, filterNotice: "Filter: nog te doen")
        let expected: [String] = ["t"]
        #expect(state.keys == expected)
    }

    @Test("Piste zonder positie komt achteraan")
    func runWithoutPositionLast() {
        let state = RunPickerState.make(tapped: "t", filtered: ["z", "a", "c"], positions: positions, filterNotice: nil)
        let expected: [String] = ["a", "t", "c", "z"]
        #expect(state.keys == expected)
    }

    @Test("Aangetikte piste zonder positie: vooraan, de rest in lijstvolgorde")
    func tappedWithoutPosition() {
        let state = RunPickerState.make(tapped: "z", filtered: ["c", "a", "z"], positions: positions, filterNotice: nil)
        let expected: [String] = ["z", "c", "a"]
        #expect(state.keys == expected)
        #expect(state.selectedIndex == 0)
    }

    @Test("Enkele piste: geen buren, onbekende sleutel geweigerd")
    func singleRun() {
        var state = RunPickerState.make(tapped: "x", filtered: ["x"], positions: [:], filterNotice: nil)
        let none: [String] = []
        #expect(state.neighbors(of: "x") == none)
        #expect(state.select("y") == false)
        #expect(state.selectedKey == "x")
    }

    @Test("Buren zijn vorige en volgende")
    func neighbors() {
        let state = RunPickerState.make(tapped: "a", filtered: ["a", "b", "c"], positions: [:], filterNotice: nil)
        let both: [String] = ["a", "c"]
        let first: [String] = ["b"]
        #expect(state.neighbors(of: "b") == both)
        #expect(state.neighbors(of: "a") == first)
    }

    @Test("Selecteren van een bekende sleutel werkt")
    func selectKnown() {
        var state = RunPickerState.make(tapped: "a", filtered: ["a", "b"], positions: [:], filterNotice: nil)
        #expect(state.select("b") == true)
        #expect(state.selectedKey == "b")
        #expect(state.selectedIndex == 1)
    }

    @Test("Filtermelding")
    func filterNoticeTexts() {
        #expect(RunPickerState.filterNotice(colorLabel: "Rood", skied: .all) == "Filter: alleen rood")
        #expect(RunPickerState.filterNotice(colorLabel: nil, skied: .skied) == "Filter: alleen geskied")
        #expect(RunPickerState.filterNotice(colorLabel: nil, skied: .todo) == "Filter: nog te doen")
        #expect(RunPickerState.filterNotice(colorLabel: "Rood", skied: .todo) == "Filter: alleen rood · nog te doen")
        #expect(RunPickerState.filterNotice(colorLabel: nil, skied: .all) == nil)
    }
}

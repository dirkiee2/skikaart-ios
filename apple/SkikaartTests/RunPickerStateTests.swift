import Foundation
import Testing
@testable import Skikaart

@Suite("Pistekiezer-toestand")
struct RunPickerStateTests {
    @Test("Gekozen piste binnen het filter: geen melding")
    func tappedInsideFilter() {
        let state = RunPickerState.make(tapped: "b", filtered: ["a", "b", "c"], all: ["a", "x", "b", "c"], filterNotice: "Filter: alleen rood")
        let expected: [String] = ["a", "b", "c"]
        #expect(state.keys == expected)
        #expect(state.selectedKey == "b")
        #expect(state.selectedIndex == 1)
        #expect(state.filterNotice == nil)
    }

    @Test("Piste buiten het filter komt op haar plek uit alle pistes")
    func tappedOutsideFilterKeepsOrder() {
        let state = RunPickerState.make(tapped: "x", filtered: ["a", "c"], all: ["a", "x", "b", "c"], filterNotice: "Filter: alleen rood")
        let expected: [String] = ["a", "x", "c"]
        #expect(state.keys == expected)
        #expect(state.selectedKey == "x")
        #expect(state.filterNotice == "Filter: alleen rood")
    }

    @Test("Filter laat niets over: alleen de gekozen piste")
    func filterLeavesNothing() {
        let state = RunPickerState.make(tapped: "x", filtered: [], all: ["a", "x"], filterNotice: "Filter: nog te doen")
        let expected: [String] = ["x"]
        #expect(state.keys == expected)
    }

    @Test("Piste in geen van beide lijsten")
    func tappedInNeitherList() {
        let state = RunPickerState.make(tapped: "z", filtered: ["a"], all: ["a", "b"], filterNotice: "Filter: alleen rood")
        let expected: [String] = ["z"]
        #expect(state.keys == expected)
    }

    @Test("Enkele piste: geen buren, onbekende sleutel geweigerd")
    func singleRun() {
        var state = RunPickerState.make(tapped: "x", filtered: ["x"], all: ["x"], filterNotice: nil)
        let none: [String] = []
        #expect(state.neighbors(of: "x") == none)
        #expect(state.select("y") == false)
        #expect(state.selectedKey == "x")
    }

    @Test("Buren zijn vorige en volgende")
    func neighbors() {
        let state = RunPickerState.make(tapped: "a", filtered: ["a", "b", "c"], all: ["a", "b", "c"], filterNotice: nil)
        let both: [String] = ["a", "c"]
        let first: [String] = ["b"]
        #expect(state.neighbors(of: "b") == both)
        #expect(state.neighbors(of: "a") == first)
    }

    @Test("Selecteren van een bekende sleutel werkt")
    func selectKnown() {
        var state = RunPickerState.make(tapped: "a", filtered: ["a", "b"], all: ["a", "b"], filterNotice: nil)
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

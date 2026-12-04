import CoreLocation
import XCTest

final class AuditExtraFlows: XCTestCase {
    @MainActor
    private func launch(_ path: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-skikaartStart", path]
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 4)
        for _ in 0..<5 {
            if element.exists && element.isHittable { break }
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.exists && element.isHittable, "Niet bereikbaar: \(element)")
        element.tap()
    }

    @MainActor
    func testFamilyJoinAndCreateRequireName() {
        let app = launch("familie/ABC-123")
        XCTAssertTrue(app.textFields["family.codeField"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.textFields["family.codeField"].value as? String, "ABC-123")
        for id in ["family.joinButton", "family.createButton"] {
            tap(app.buttons[id], in: app)
            let alert = app.alerts["Vul je naam in"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            alert.buttons["OK"].tap()
        }
    }

    @MainActor
    func testCancelImportReturnsToTrackWithoutError() {
        let app = launch("skidag")
        let importButton = app.buttons["track.importButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 30))
        importButton.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Annuleer", "Annuleren", "Close", "Sluit"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15), "Bestandskiezer heeft geen sluitknop")
        cancel.tap()
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertFalse(app.alerts["Importeren mislukt"].waitForExistence(timeout: 2), "Annuleren werd als importfout getoond")
    }

    @MainActor
    func testIschglRoutePreferences() {
        let app = launch("gebied/7c2f2690d339/route/26-14")
        let first = app.buttons["Snelste"]
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        let choices = [
            ("Snelste", "Alle geprepareerde pistes"),
            ("Tot rood", "Zoveel mogelijk rood of makkelijker"),
            ("Liever blauw", "Zwaarder alleen als het moet"),
            ("Alleen blauw", "Desnoods een lift omlaag")
        ]
        for (label, note) in choices {
            let option = app.buttons[label]
            if !option.isHittable {
                let row = app.scrollViews.containing(.button, identifier: "Snelste").firstMatch
                if row.exists { row.swipeLeft() }
            }
            tap(option, in: app)
            XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 8))
        }
    }

    @MainActor
    func testDayDetailAndFullScreenReplay() async throws {
        let device = XCUIDevice.shared
        let original = device.location
        defer { device.location = original }
        let app = launch("skidag/start")
        let stop = app.buttons["track.stopButton"]
        XCTAssertTrue(stop.waitForExistence(timeout: 35))
        // Kleine stappen bij Ischgl geven de opname realistische GPS-beweging.
        for index in 0..<7 {
            let sample = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: 46.9645 + Double(index) * 0.00012, longitude: 10.2985),
                altitude: 2250 - Double(index) * 8,
                horizontalAccuracy: 5, verticalAccuracy: 3, timestamp: Date()
            )
            device.location = XCUILocation(location: sample)
            try await Task.sleep(for: .seconds(2))
        }
        stop.tap()
        tap(app.buttons["track.todayDetailLink"], in: app)
        let picker = app.segmentedControls["dayDetail.colorModePicker"]
        tap(picker.buttons["Snelheid"], in: app)
        tap(picker.buttons["Pistes & liften"], in: app)
        tap(app.buttons["dayDetail.interactiveReplayButton"], in: app)
        let close = app.buttons["fullReplay.closeButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        for id in ["fullReplay.mode.speed", "fullReplay.mode.piste",
                   "fullReplay.satelliteButton", "fullReplay.followButton",
                   "dayReplay.speedButton", "dayReplay.playButton", "dayReplay.nextButton",
                   "dayReplay.prevButton"] {
            tap(app.buttons[id].firstMatch, in: app)
        }
        close.tap()
        tap(app.buttons["dayDetail.deleteButton"], in: app)
        XCTAssertTrue(app.buttons["Verwijder dag"].waitForExistence(timeout: 5))
        tap(app.buttons["Annuleer"], in: app)
        XCTAssertTrue(app.buttons["dayDetail.deleteButton"].waitForExistence(timeout: 5))
    }
}

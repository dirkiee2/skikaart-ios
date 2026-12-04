import XCTest

final class AuditExtraSaved: XCTestCase {
    let areaID = "7c2f2690d339"

    @MainActor
    private func start(_ route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-skikaartStart", route]
        app.launch()
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 1) {
            for label in ["Allow While Using App", "Sta toe bij gebruik van app", "Allow", "Sta toe"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                break
            }
        }
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 12)
        for _ in 0..<4 where !element.exists || !element.isHittable {
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.exists && element.isHittable, "Control unavailable: \(element)")
        element.tap()
    }

    @MainActor
    private func snapshot(_ name: String, _ app: XCUIApplication) {
        let photo = XCTAttachment(screenshot: app.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    @MainActor
    func testLayersControls() {
        let app = start("")
        tap(app.buttons["map.layersButton"], in: app)
        let picker = app.segmentedControls["layers.appearancePicker"]
        for title in ["Licht", "Donker", "Automatisch"] {
            tap(picker.buttons[title], in: app)
            XCTAssertTrue(picker.buttons[title].isSelected)
        }
        for key in ["Food", "Views", "Practical", "Services", "SkiedRuns"] {
            let toggle = app.switches["layers.toggle" + key].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 3))
            let initial = toggle.value as? String
            tap(toggle, in: app)
            XCTAssertNotEqual(toggle.value as? String, initial)
            tap(toggle, in: app)
            XCTAssertEqual(toggle.value as? String, initial)
        }
        snapshot("kaartlagen", app)
        tap(app.buttons["layers.closeButton"], in: app)
        XCTAssertFalse(picker.exists)
    }

    @MainActor
    func testWeatherRefresh() {
        let app = start("gebied/" + areaID + "/weer")
        let refresh = app.buttons["Ververs weerbericht"]
        tap(refresh, in: app)
        let available = app.staticTexts["Nu op de berg"].firstMatch
        if !available.waitForExistence(timeout: 20) {
            tap(app.buttons["Opnieuw proberen"], in: app)
            XCTAssertTrue(available.waitForExistence(timeout: 20), "Bergweer ontbreekt ook na opnieuw proberen")
        }
        snapshot("bergweer-ververst", app)
    }

    @MainActor
    func testSavedFavoriteOpensArea() {
        let app = start("gebied/" + areaID)
        let star = app.buttons["area.favoriteButton"]
        XCTAssertTrue(star.waitForExistence(timeout: 30))
        if star.label == "Zet bij favorieten" { tap(star, in: app) }
        XCTAssertEqual(star.label, "Verwijder uit favorieten")
        app.terminate()
        let saved = start("bewaard")
        let row = saved.buttons["saved.area." + areaID].firstMatch
        tap(row, in: saved)
        let openedStar = saved.buttons["area.favoriteButton"]
        XCTAssertTrue(openedStar.waitForExistence(timeout: 10))
        XCTAssertEqual(openedStar.label, "Verwijder uit favorieten")
        tap(openedStar, in: saved)
        XCTAssertEqual(openedStar.label, "Zet bij favorieten")
        snapshot("bewaard-gebied-geopend", saved)
    }

    @MainActor
    func testOfflineDownload() {
        let app = start("gebied/" + areaID)
        tap(app.buttons["area.offlineButton"], in: app)
        let save = app.buttons["offline.saveButton"]
        let update = app.buttons["offline.updateButton"]
        if save.waitForExistence(timeout: 4) {
            tap(save, in: app)
        } else if update.exists {
            tap(update, in: app)
        } else {
            tap(app.buttons["Ontbrekende delen opnieuw"], in: app)
        }
        let busy = app.staticTexts["Bezig met bewaren…"].firstMatch
        let complete = app.staticTexts["Offline bewaard"].firstMatch
        XCTAssertTrue(busy.waitForExistence(timeout: 5) || complete.exists, "Geen voortgang na de downloadactie")
        snapshot("offline-download-gestart", app)
    }
}

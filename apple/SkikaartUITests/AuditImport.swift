import XCTest

final class AuditImport: XCTestCase {
    @MainActor
    private func openItem(_ names: [String], in app: XCUIApplication) -> Bool {
        let predicate = NSPredicate(format: "label IN[c] %@ OR identifier IN[c] %@", names, names)
        let item = app.descendants(matching: .any).matching(predicate).firstMatch
        guard item.waitForExistence(timeout: 3), item.isHittable else { return false }
        item.tap()
        return true
    }

    @MainActor
    private func findGPX(in app: XCUIApplication) -> XCUIElement {
        let file = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", "SkiAuditGPX")).firstMatch
        for _ in 0..<7 {
            if file.waitForExistence(timeout: 2), file.isHittable { break }
            if openItem(["Skikaart", "De Skikaart"], in: app) { continue }
            if openItem(["On My iPhone", "Op mijn iPhone"], in: app) { continue }
            if openItem(["Browse", "Blader"], in: app) { continue }
            let back = app.navigationBars.buttons.firstMatch
            if back.exists && back.isHittable { back.tap() }
        }
        return file
    }

    @MainActor
    private func press(_ item: XCUIElement, in app: XCUIApplication) {
        _ = item.waitForExistence(timeout: 8)
        for _ in 0..<5 where !item.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(item.isHittable, "Onbereikbaar: \(item)")
        item.tap()
    }

    @MainActor
    func testImportGPXReplayPersistAndRemove() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SKIKAART_AUDIT_LOCAL_FAMILY"] = "1"
        app.launchArguments = ["-skikaartStart", "skidag"]
        app.launch()
        press(app.buttons["track.importButton"], in: app)
        let file = findGPX(in: app)
        XCTAssertTrue(file.isHittable, "De aangeleverde GPX ontbreekt in de systeemkiezer")
        file.tap()
        _ = openItem(["Open", "Openen", "Done", "Gereed"], in: app)
        let day = app.buttons["track.dayRow.2023-02-17"]
        press(day, in: app)
        let replay = app.buttons["dayDetail.interactiveReplayButton"]
        press(replay, in: app)
        let close = app.buttons["fullReplay.closeButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        press(app.buttons["dayReplay.playButton"].firstMatch, in: app)
        press(app.buttons["dayReplay.speedButton"].firstMatch, in: app)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "GPX-replay-17-februari"
        picture.lifetime = .keepAlways
        add(picture)
        close.tap()
        app.terminate()
        app.launch()
        press(day, in: app)
        press(app.buttons["dayDetail.deleteButton"], in: app)
        press(app.buttons["Verwijder dag"], in: app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["track.importButton"].waitForExistence(timeout: 15))
        XCTAssertFalse(day.exists)
    }
}

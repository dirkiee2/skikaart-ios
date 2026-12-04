import XCTest

final class AuditRemainingControls: XCTestCase {
    private let area = "gebied/7c2f2690d339"

    @MainActor
    private func start(_ route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SKIKAART_AUDIT_LOCAL_FAMILY"] = "1"
        app.launchArguments = ["-skikaartStart", route]
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 12)
        for _ in 0..<6 where !element.isHittable {
            let view = app.collectionViews.firstMatch
            if view.exists { view.swipeUp() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.isHittable, "Onbereikbaar element: \(element)")
        element.tap()
    }

    @MainActor
    private func closeShareSheet(_ app: XCUIApplication) {
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Sluit", "Cancel", "Annuleer", "Dismiss"])).firstMatch
        if close.waitForExistence(timeout: 5) { close.tap(); return }
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Deelblad ontbreekt")
        sheet.swipeDown()
    }

    @MainActor
    func testLocateAndRecenter() {
        let app = start(area)
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 30))
        tap(app.buttons["map.locateButton"], app)
        tap(app.buttons["map.recenterButton"], app)
        XCTAssertTrue(app.buttons["map.layersButton"].exists)
    }

    @MainActor
    func testCollapseAndReopenArea() {
        let app = start(area)
        let route = app.buttons["area.routeButton"]
        XCTAssertTrue(route.waitForExistence(timeout: 30))
        let pill = app.buttons["map.reopenAreaPill"]
        for _ in 0..<3 where !pill.isHittable {
            let sheet = app.sheets.firstMatch
            if sheet.exists {
                let grip = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01))
                grip.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            } else {
                let grip = route.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                grip.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))
            }
        }
        tap(pill, app)
        XCTAssertTrue(route.waitForExistence(timeout: 10))
    }

    @MainActor
    func testWhereAmI() {
        let app = start(area)
        tap(app.buttons["area.whereAmIButton"], app)
        XCTAssertTrue(app.buttons["Deel"].waitForExistence(timeout: 35), "Locatie leverde geen deelbaar resultaat op")
    }

    @MainActor
    func testSelectPointOnMap() {
        let app = start(area)
        tap(app.buttons["area.routeButton"], app)
        let mapPick = app.buttons["Kies op de kaart"]
        if !mapPick.waitForExistence(timeout: 3) { tap(app.buttons["route.fromButton"], app) }
        tap(mapPick, app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.32)).tap()
        let picked = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Punt op de kaart")).firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 12))
    }

    @MainActor
    func testShareRunAndDismiss() {
        let app = start(area + "/piste/26")
        tap(app.buttons["Deel"], app)
        closeShareSheet(app)
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testMeetingTimeAndShareSheet() {
        let app = start(area + "/piste/26")
        tap(app.buttons["Ontmoetingspunt"], app)
        let times = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}"))
        let secondTime = times.element(boundBy: 1)
        tap(secondTime, app)
        XCTAssertTrue(secondTime.isSelected)
        tap(app.buttons["Deel ontmoetingspunt"], app)
        closeShareSheet(app)
        XCTAssertTrue(app.buttons["Deel ontmoetingspunt"].waitForExistence(timeout: 10))
    }
}

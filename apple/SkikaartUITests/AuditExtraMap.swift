import XCTest

@MainActor
final class AuditExtraMap: XCTestCase {
    private let area = "gebied/7c2f2690d339"

    private func launch(_ path: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-skikaartStart", path]
        app.launch()
        return app
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 8)
        let list = app.collectionViews.firstMatch
        for _ in 0..<5 where !element.isHittable {
            if list.exists { list.swipeUp() } else { app.swipeUp() }
        }
        XCTAssertTrue(element.isHittable, "Control unavailable: \(element)", file: file, line: line)
        element.tap()
    }

    private func checkPlanner(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["route.toButton"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["route.fromButton"].exists)
    }

    func testMapTerrainAndDismiss() {
        let app = launch("kaart/47.01,10.29,13")
        tap(app.buttons["map.3dButton"], in: app)
        let close = app.buttons["Sluit 3D-kaart"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        close.tap()
        XCTAssertTrue(app.buttons["map.3dButton"].waitForExistence(timeout: 10))
    }

    func testMapLayersSwitches() {
        let app = launch("lagen")
        let close = app.buttons["layers.closeButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        for id in ["toggleFood", "toggleViews", "togglePractical", "toggleServices", "toggleSkiedRuns"] {
            let item = app.switches["layers." + id].firstMatch
            let previous = item.value as? String
            tap(item, in: app)
            XCTAssertNotEqual(item.value as? String, previous, id)
            tap(item, in: app)
            XCTAssertEqual(item.value as? String, previous, id)
        }
        tap(close, in: app)
        XCTAssertTrue(app.buttons["map.layersButton"].waitForExistence(timeout: 10))
    }

    func testRunFlyOver() {
        let app = launch(area + "/piste/26")
        tap(app.buttons["run.flyButton"], in: app)
        tap(app.buttons["run3d.closeButton"], in: app)
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15))
    }

    func testRunRouteToStart() {
        let app = launch(area + "/piste/26")
        tap(app.buttons["run.routeButton"], in: app)
        checkPlanner(app)
    }

    func testLiftBottomRoute() {
        let app = launch(area)
        let lifts = app.segmentedControls["area.tabPicker"].buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Liften")).firstMatch
        tap(lifts, in: app)
        let lift = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "bahn")).firstMatch
        tap(lift, in: app)
        tap(app.buttons["Route naar dalstation"], in: app)
        checkPlanner(app)
    }

    func testRestaurantRoute() {
        let app = launch(area)
        tap(app.buttons["area.searchButton"], in: app)
        let search = app.searchFields.firstMatch
        tap(search, in: app)
        search.typeText("paznauner taja")
        tap(app.buttons["search.poi.Paznauner Thaya"].firstMatch, in: app)
        tap(app.buttons["Route hierheen"], in: app)
        checkPlanner(app)
    }
}

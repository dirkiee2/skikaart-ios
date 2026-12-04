import XCTest

@MainActor
final class AuditFamily: XCTestCase {
    let code = "QA1-234"
    private func start(_ route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SKIKAART_AUDIT_LOCAL_FAMILY"] = "1"
        app.launchArguments = ["-skikaartStart", route]
        app.launch()
        return app
    }

    private func tap(_ item: XCUIElement, _ app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<4 where !item.isHittable { list.swipeUp() }
        for _ in 0..<6 where !item.isHittable { list.swipeDown() }
        XCTAssertTrue(item.isHittable, "Onbereikbare knop: \(item)")
        item.tap()
    }

    private func leave(_ app: XCUIApplication) {
        tap(app.buttons["Groep verlaten"], app)
        let confirm = app.buttons["Verlaten"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.textFields["family.nameField"].waitForExistence(timeout: 10))
    }

    private func openGroup(join: Bool) -> XCUIApplication {
        let app = start("familie/" + code)
        let name = app.textFields["family.nameField"]
        if !name.waitForExistence(timeout: 6) { leave(app) }
        name.tap()
        name.typeText("Testskier\n")
        if join {
            let codeField = app.textFields["family.codeField"]
            if codeField.value as? String != code {
                tap(codeField, app)
                codeField.typeText(code + "\n")
            }
        }
        let enter = app.buttons[join ? "family.joinButton" : "family.createButton"]
        tap(enter, app)
        XCTAssertTrue(app.navigationBars["Testfamilie"].waitForExistence(timeout: 18))
        return app
    }

    func testCreateInviteAndMapMember() {
        let app = openGroup(join: false)
        tap(app.buttons["Nodig familie uit"], app)
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Sluit", "Annuleer", "Cancel"])).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 4) || close.exists || app.sheets.firstMatch.exists)
        // Dismiss by relaunching after verifying presentation. No recipient is selected.
        let family = start("familie")
        let guest = family.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgenoot")).firstMatch
        tap(guest, family)
        XCTAssertTrue(family.buttons["map.layersButton"].waitForExistence(timeout: 10))
    }

    func testJoinPlanMeetingLocationAndLeave() {
        let app = openGroup(join: true)
        tap(app.buttons["Verwijder"].firstMatch, app)
        let empty = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Nog geen ontmoetingspunt")).firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 8))
        tap(app.buttons["Testlunch, niet voltooid"], app)
        XCTAssertTrue(app.buttons["Testlunch, voltooid"].waitForExistence(timeout: 5))
        tap(app.buttons["Verwijder Testlunch"], app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Nog niets gepland")).firstMatch.waitForExistence(timeout: 8))
        let share = app.switches["Deel mijn locatie met de familie"].firstMatch
        tap(share, app)
        let state = share.value as? String
        tap(share, app)
        XCTAssertNotEqual(state, share.value as? String)
        leave(app)
    }
}

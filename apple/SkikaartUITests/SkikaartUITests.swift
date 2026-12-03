import XCTest

/// Interactieve XCUITest-suite die de native SwiftUI-app echt bedient op de iOS 26-simulator:
/// zoeken en typen, gebieden openen, tabs en kleurfilters schakelen, piste-detail + 3D-cover openen,
/// route interactief plannen en omdraaien, Mijn skidag starten/stoppen, Familie invullen en Offline openen.
final class SkikaartUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    @MainActor
    private func launchApp(start: String = "") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-skikaartStart", start]
        app.launch()
        dismissSystemAlertsIfNeeded()
        return app
    }

    @MainActor
    private func dismissSystemAlertsIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 1) else { return }
        for title in [
            "Sta toe bij gebruik van app",
            "Sta altijd toe",
            "Sta toe",
            "Allow While Using App",
            "Always Allow",
            "Allow",
        ] {
            let button = alert.buttons[title]
            if button.exists {
                button.tap()
                return
            }
        }
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func scrollSheetUp(in app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        if list.exists {
            list.swipeUp()
        } else {
            app.swipeUp()
        }
    }

    @MainActor
    private func scrollUntilHittable(
        _ element: XCUIElement,
        in app: XCUIApplication,
        timeout: TimeInterval = 20,
        maxSwipes: Int = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> Bool {
        if !element.waitForExistence(timeout: timeout) {
            var swipes = 0
            while !element.exists && swipes < maxSwipes {
                scrollSheetUp(in: app)
                swipes += 1
            }
        }
        guard element.exists else {
            XCTFail("Element '\(element.identifier)' niet gevonden binnen \(Int(timeout))s", file: file, line: line)
            return false
        }
        var swipes = 0
        while !element.isHittable && swipes < maxSwipes {
            scrollSheetUp(in: app)
            swipes += 1
        }
        return element.isHittable
    }

    @MainActor
    private func tapWhenReady(
        _ element: XCUIElement,
        in app: XCUIApplication,
        timeout: TimeInterval = 20,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let ready = scrollUntilHittable(element, in: app, timeout: timeout, file: file, line: line)
        XCTAssertTrue(ready, "Element '\(element.identifier)' is niet tikbaar", file: file, line: line)
        element.tap()
    }

    // MARK: - 1. Zoeken, Ischgl openen, tabs wisselen & kleurfilter

    @MainActor
    func test01_searchOpenIschglTabsAndFilter() {
        let app = launchApp()

        // Wacht tot de skigebiedenindex geladen is.
        let largestHeader = app.staticTexts["Grootste skigebieden"]
        XCTAssertTrue(largestHeader.waitForExistence(timeout: 25), "Startscherm met Grootste skigebieden laadde niet")
        capture("01-start", app: app)

        // Zoek naar Ischgl en tik op het resultaat.
        let searchField = app.textFields["search.field"]
        tapWhenReady(searchField, in: app, timeout: 10)
        searchField.typeText("Ischgl")

        let ischglResult = app.buttons["area.row.7c2f2690d339"].firstMatch
        tapWhenReady(ischglResult, in: app, timeout: 15)

        // Controleer dat Ischgl volledig geladen is.
        let routeButton = app.buttons["area.routeButton"]
        XCTAssertTrue(routeButton.waitForExistence(timeout: 25), "Ischgl-gebiedsoverzicht laadde niet")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "liften")).firstMatch.waitForExistence(timeout: 10),
            "Gebiedsstatistieken (liften) ontbreken"
        )
        capture("02-ischgl-via-zoeken", app: app)

        // Wissel naar Liften-tab en weer terug naar Pistes.
        let tabPicker = app.segmentedControls["area.tabPicker"]
        XCTAssertTrue(scrollUntilHittable(tabPicker, in: app, timeout: 10), "Tab-kiezer niet zichtbaar")
        let liftsSegment = tabPicker.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Liften")).firstMatch
        XCTAssertTrue(liftsSegment.waitForExistence(timeout: 10), "Liften-tab niet gevonden")
        liftsSegment.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "bahn")).firstMatch.waitForExistence(timeout: 10),
            "Liftenlijst toonde geen liften"
        )

        let pistesSegment = tabPicker.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Pistes")).firstMatch
        pistesSegment.tap()

        // Activeer een moeilijkheids-kleurfilter en zet het weer uit.
        let firstFilterChip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Filter op")).firstMatch
        tapWhenReady(firstFilterChip, in: app, timeout: 10)
        let activeFilterChip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", actief")).firstMatch
        XCTAssertTrue(activeFilterChip.waitForExistence(timeout: 5), "Kleurfilter werd niet actief")
        capture("03-ischgl-kleurfilter", app: app)
        activeFilterChip.tap()
    }

    @MainActor
    private func openRoutePicker(
        expectedPlaceholder: String,
        buttonId: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let field = app.textFields["route.pickerField"]
        if field.waitForExistence(timeout: 2),
           (field.placeholderValue ?? "").localizedCaseInsensitiveContains(expectedPlaceholder) {
            return field
        }
        tapWhenReady(app.buttons[buttonId], in: app, timeout: 10, file: file, line: line)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Route-zoekveld verscheen niet voor \(buttonId)", file: file, line: line)
        return field
    }

    // MARK: - 2. Piste zoeken, hoogteprofiel controleren en 3D-scherm openen/sluiten

    @MainActor
    func test02_openPisteHeightProfileAnd3DCover() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open zoeken via het vergrootglas in de compacte gebiedskop (v2.1.0) en zoek naar skiroute 26.
        tapWhenReady(app.buttons["area.searchButton"], in: app, timeout: 10)
        let searchField = app.textFields["search.field"]
        tapWhenReady(searchField, in: app, timeout: 10)
        searchField.typeText("26")

        let piste26 = app.buttons["search.run.26"].firstMatch
        tapWhenReady(piste26, in: app, timeout: 15)

        // Controleer detailweergave en DEM-hoogteprofiel.
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15), "Piste-detailscherm opende niet")
        XCTAssertTrue(
            app.staticTexts["Hoogteprofiel"].waitForExistence(timeout: 25),
            "Swift Charts hoogteprofiel verscheen niet"
        )
        capture("04-piste-26-profiel", app: app)

        // Open 3D fullScreenCover en sluit weer netjes terug naar het pistes-detail.
        let view3d = app.buttons["run.view3dButton"]
        tapWhenReady(view3d, in: app, timeout: 10)

        let close3d = app.buttons["run3d.closeButton"]
        XCTAssertTrue(close3d.waitForExistence(timeout: 10), "3D-weergave opende niet")
        capture("05-piste-3d-cover", app: app)
        close3d.tap()

        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 10), "Keerde niet terug naar piste-detail na sluiten 3D")
    }

    // MARK: - 3. Interactief een route plannen (26 -> 14), omdraaien en voorkeur kiezen

    @MainActor
    func test03_planRouteInteractivelyAndSwap() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        tapWhenReady(app.buttons["area.routeButton"], in: app, timeout: 25)

        // Kies beginpunt: 26 (houd rekening met automatisch geopende beginpunt/bestemming-kiezer).
        let fromPicker = openRoutePicker(expectedPlaceholder: "beginpunt", buttonId: "route.fromButton", in: app)
        tapWhenReady(fromPicker, in: app, timeout: 10)
        fromPicker.typeText("26")
        tapWhenReady(app.buttons["route.pickRun.26"].firstMatch, in: app, timeout: 15)

        // Kies bestemming: 14.
        let toPicker = openRoutePicker(expectedPlaceholder: "bestemming", buttonId: "route.toButton", in: app)
        tapWhenReady(toPicker, in: app, timeout: 10)
        toPicker.typeText("14")
        tapWhenReady(app.buttons["route.pickRun.14"].firstMatch, in: app, timeout: 15)

        // Wacht op de berekende reistijd en route-samenvatting.
        let durationLabel = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "min")).firstMatch
        XCTAssertTrue(durationLabel.waitForExistence(timeout: 25), "Route werd niet berekend")
        capture("06-route-26-naar-14", app: app)

        // Draai Van en Naar om en schakel voorkeur naar 'Tot rood'.
        tapWhenReady(app.buttons["route.swapButton"], in: app, timeout: 10)
        XCTAssertTrue(durationLabel.waitForExistence(timeout: 20), "Omgedraaide route werd niet berekend")

        let redPref = app.buttons["Tot rood"]
        if redPref.waitForExistence(timeout: 5) && redPref.isHittable {
            redPref.tap()
        }
        capture("07-route-geswapt", app: app)
    }

    // MARK: - 4. Mijn skidag starten & stoppen + Familie-formulier invullen

    @MainActor
    func test04_skiDayStartStopAndFamilySetup() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open Mijn skidag via de zwevende Liquid Glass-knop rechtsboven.
        tapWhenReady(app.buttons["map.trackButton"], in: app, timeout: 10)
        let startButton = app.buttons["track.startButton"]
        tapWhenReady(startButton, in: app, timeout: 10)
        dismissSystemAlertsIfNeeded()

        let stopButton = app.buttons["track.stopButton"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 15), "Skidag-opname startte niet")
        capture("08-skidag-actief", app: app)

        stopButton.tap()
        XCTAssertTrue(startButton.waitForExistence(timeout: 10), "Skidag-opname stopte niet netjes")

        // Open Familie via de zwevende Liquid Glass-knop en vul naam + uitnodigingscode in.
        tapWhenReady(app.buttons["map.familyButton"], in: app, timeout: 10)
        let nameField = app.textFields["family.nameField"]
        tapWhenReady(nameField, in: app, timeout: 10)
        nameField.typeText("Lisa")

        let codeField = app.textFields["family.codeField"]
        tapWhenReady(codeField, in: app, timeout: 10)
        codeField.typeText("ABC-123\n")

        let joinButton = app.buttons["family.joinButton"]
        XCTAssertTrue(scrollUntilHittable(joinButton, in: app, timeout: 10), "Knop 'Doe mee' niet zichtbaar")
        XCTAssertTrue(joinButton.isEnabled, "Knop 'Doe mee' hoort actief te zijn met ingevulde code")
        capture("09-familie-ingevuld", app: app)
    }

    // MARK: - 5. Offline bewaren-scherm openen vanuit gebiedsoverzicht

    @MainActor
    func test05_openOfflineSaveScreen() {
        let app = launchApp(start: "gebied/5372192bd888")
        tapWhenReady(app.buttons["area.offlineButton"], in: app, timeout: 25)

        XCTAssertTrue(
            app.staticTexts["Basiskaart en reliëf (zoom 10–15)"].waitForExistence(timeout: 10),
            "Offline-scherm toonde de inhoudslijst niet"
        )
        let saveOrUpdateExists =
            app.buttons["offline.saveButton"].waitForExistence(timeout: 5)
            || app.buttons["offline.updateButton"].waitForExistence(timeout: 2)
        XCTAssertTrue(saveOrUpdateExists, "Offline bewaar- of bijwerkknop ontbreekt")
        capture("10-offline-scherm", app: app)
    }

    // MARK: - 6. Plekken op de berg, filterchips en fonetisch zoeken (Paznauner Thaya & Alpenhaus)

    @MainActor
    func test06_searchMissingMountainPlacesAndFilter() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open Plekken-tab en wacht tot alle bergplekken geladen zijn (niet meer afgekapt na 25 tegels).
        let tabPicker = app.segmentedControls["area.tabPicker"]
        XCTAssertTrue(scrollUntilHittable(tabPicker, in: app, timeout: 10), "Tab-kiezer niet zichtbaar")
        let placesSegment = tabPicker.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Plekken (")).firstMatch
        XCTAssertTrue(placesSegment.waitForExistence(timeout: 25), "Plekken werden niet geladen")
        placesSegment.tap()

        // Activeer het filter 'Op de berg' en scrol omhoog zodat de gefilterde berghutten in beeld komen.
        let onSlopeChip = app.buttons["Filter op Op de berg"]
        tapWhenReady(onSlopeChip, in: app, timeout: 10)
        XCTAssertTrue(
            app.buttons["Filter Op de berg, actief"].waitForExistence(timeout: 5),
            "Filter 'Op de berg' werd niet actief"
        )
        scrollSheetUp(in: app)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Op de berg (")).firstMatch.waitForExistence(timeout: 10),
            "Sectiekop 'Op de berg (...)' ontbreekt na filteren"
        )
        capture("11-plekken-op-de-berg", app: app)

        // Zoek fonetisch naar "paznauner taja" en open Paznauner Thaya (die eerder afgekapt werd na 25 tegels).
        tapWhenReady(app.buttons["area.searchButton"], in: app, timeout: 10)
        let searchField = app.textFields["search.field"]
        tapWhenReady(searchField, in: app, timeout: 10)
        searchField.typeText("paznauner taja")

        let thayaResult = app.buttons["search.poi.Paznauner Thaya"].firstMatch
        tapWhenReady(thayaResult, in: app, timeout: 15)
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Route hierheen")).firstMatch.waitForExistence(timeout: 15),
            "Plek-detailscherm voor Paznauner Thaya opende niet"
        )
        capture("12-zoek-paznauner-thaya", app: app)
    }
}

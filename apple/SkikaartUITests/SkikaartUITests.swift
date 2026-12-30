import XCTest

/// Interactieve XCUITest-suite voor de native iOS 26 SwiftUI-app:
/// Liquid Glass TabView (Kaart, Skidag, Familie, Bewaard, Zoeken), live opname-accessory,
/// Kaartlagen (#1), bergweer (#6), geskiede pistes (#7), routeplanner en fonetisch zoeken.
final class SkikaartUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    @MainActor
    private func launchApp(start: String = "", extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-skikaartStart", start] + extraArguments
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

    // Een halfopen blad maakt rijen buiten beeld pas aan bij het scrollen.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, name: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 {
            if element.waitForExistence(timeout: 3), element.isHittable { return }
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
        let visible = element.waitForExistence(timeout: 10) && element.isHittable
        if !visible { capture("ontbreekt-" + name, app: app) }
        XCTAssertTrue(visible, "Niet zichtbaar: " + name, file: file, line: line)
    }

    @MainActor
    private func returnToTop(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 {
            if element.exists && element.isHittable { return }
            app.collectionViews.firstMatch.swipeDown(velocity: .slow)
        }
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
        if !ready { capture("niet-tikbaar-" + element.identifier, app: app) }
        XCTAssertTrue(ready, "Element '\(element.identifier)' is niet tikbaar", file: file, line: line)
        element.tap()
    }

    @MainActor
    private func tapTab(_ names: [String], in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for name in names {
            let tabButton = app.tabBars.buttons[name]
            if tabButton.waitForExistence(timeout: 6) {
                tabButton.tap()
                return
            }
        }
        // Fallback voor iOS 26 aparte zoekknop buiten de reguliere tabBar-groep.
        for name in names {
            let btn = app.buttons[name].firstMatch
            if btn.waitForExistence(timeout: 4) {
                btn.tap()
                return
            }
        }
        XCTFail("Tabblad \(names.joined(separator: " / ")) niet gevonden", file: file, line: line)
    }

    /// Veegt de pistekiezer naar een andere piste. Links eerst; ligt de gekozen piste het verst naar het oosten
    /// (geen kaartje rechts), dan de andere kant op.
    @MainActor
    private func swipeToOtherRun(_ carousel: XCUIElement, from current: String, file: StaticString = #filePath, line: UInt = #line) {
        for towardsEast in [true, false] {
            if towardsEast { carousel.swipeLeft() } else { carousel.swipeRight() }
            let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", current), object: carousel)
            if XCTWaiter().wait(for: [moved], timeout: 6) == .completed { return }
        }
        XCTFail("Veeg wisselde de gekozen piste niet", file: file, line: line)
    }

    @MainActor
    private func typeInSearch(_ query: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let searchField = app.textFields["search.query"].firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 12), "Zoekveld verscheen niet", file: file, line: line)
        searchField.tap()
        searchField.typeText(query)
    }

    // MARK: - 1. iOS 26 TabView, Zoeken-tab, Ischgl openen, bergweer & kleurfilter

    @MainActor
    func test01_tabsSearchOpenIschglAndFilter() {
        let app = launchApp()

        // Opstartscherm toont de schermvullende kaart met de zwevende iOS 26-tabbalk en Kaartlagen-knop.
        XCTAssertTrue(app.buttons["map.layersButton"].waitForExistence(timeout: 20), "Kaartlagen-knop niet zichtbaar op startscherm")
        capture("01-start-tabbar", app: app)

        // Open het aparte iOS 26-zoektabblad en zoek naar Ischgl.
        tapTab(["Zoeken", "Search"], in: app)
        XCTAssertTrue(app.staticTexts["Grootste skigebieden"].waitForExistence(timeout: 20), "Zoektab met Grootste skigebieden laadde niet")
        typeInSearch("Ischgl", in: app)

        let ischglResult = app.buttons["area.row.7c2f2690d339"].firstMatch
        tapWhenReady(ischglResult, in: app, timeout: 15)

        // Controleer dat Ischgl op de kaarttab geopend is.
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
        let lift = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "area.lift.")).firstMatch
        reveal(lift, in: app, name: "liftenlijst")
        capture("02b-liften", app: app)
        returnToTop(tabPicker, in: app)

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

    // MARK: - 2. Piste zoeken, hoogteprofiel, piste afvinken (#7) en 3D-scherm

    @MainActor
    func test02_openPisteProfileCheckOffAnd3D() {
        // Lichte 3D-pagina: het echte WebGL-terrein overbelastte de CI-simulator, waarna de start in test03 vastliep.
        let app = launchApp(start: "gebied/7c2f2690d339", extraArguments: ["-skikaart3DTestPage", "YES"])
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open zoeken via het vergrootglas in de gebiedskop -> iOS 26 Zoeken-tab -> zoek piste 26.
        tapWhenReady(app.buttons["area.searchButton"], in: app, timeout: 10)
        typeInSearch("26", in: app)

        let piste26 = app.buttons["search.run.26"].firstMatch
        tapWhenReady(piste26, in: app, timeout: 15)

        // Controleer detailweergave, piste-afvinkknop (#7) en DEM-hoogteprofiel.
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15), "Piste-detailscherm opende niet")
        let skiedToggle = app.buttons["run.skiedToggleButton"]
        tapWhenReady(skiedToggle, in: app, timeout: 10)
        XCTAssertTrue(
            app.staticTexts["Geskied"].waitForExistence(timeout: 5),
            "Piste werd niet als geskied gemarkeerd"
        )
        // Valt het netwerk even weg, dan moet de skiër het profiel alsnog kunnen laden.
        let retryProfile = app.buttons["run.retryProfileButton"]
        let profileOrRetry = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN %@", ["run.profileTitle", "run.retryProfileButton"])
        ).firstMatch
        reveal(profileOrRetry, in: app, name: "hoogteprofiel of herstelknop")
        if retryProfile.exists {
            capture("04a-hoogte-niet-geladen", app: app)
            tapWhenReady(retryProfile, in: app, timeout: 10)
        }
        reveal(app.staticTexts["run.profileTitle"], in: app, name: "hoogteprofiel")
        capture("04-piste-26-geskied-profiel", app: app)

        // Open 3D fullScreenCover en sluit weer netjes terug naar het piste-detail.
        let view3d = app.buttons["run.view3dButton"]
        tapWhenReady(view3d, in: app, timeout: 10)

        let close3d = app.buttons["run3d.closeButton"]
        XCTAssertTrue(close3d.waitForExistence(timeout: 10), "3D-weergave opende niet")
        capture("05-piste-3d-cover", app: app)
        close3d.tap()

        returnToTop(app.buttons["run.routeButton"], in: app)
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 10), "Keerde niet terug naar piste-detail na sluiten 3D")
    }

    // MARK: - 3. Interactief een route plannen (26 -> 14), omdraaien en voorkeur kiezen

    @MainActor
    func test03_planRouteInteractivelyAndSwap() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        tapWhenReady(app.buttons["area.routeButton"], in: app, timeout: 25)

        let fromPicker = openRoutePicker(expectedPlaceholder: "beginpunt", buttonId: "route.fromButton", in: app)
        tapWhenReady(fromPicker, in: app, timeout: 10)
        fromPicker.typeText("26\n")
        tapWhenReady(app.buttons["route.pickRun.26"].firstMatch, in: app, timeout: 15)

        let toPicker = openRoutePicker(expectedPlaceholder: "bestemming", buttonId: "route.toButton", in: app)
        tapWhenReady(toPicker, in: app, timeout: 10)
        toPicker.typeText("14\n")
        tapWhenReady(app.buttons["route.pickRun.14"].firstMatch, in: app, timeout: 15)

        let durationLabel = app.staticTexts["route.totalMinutes"]
        reveal(durationLabel, in: app, name: "route-heen")
        XCTAssertTrue(durationLabel.label.contains("min"))
        capture("06-route-26-naar-14", app: app)

        returnToTop(app.buttons["route.swapButton"], in: app)
        tapWhenReady(app.buttons["route.swapButton"], in: app, timeout: 10)
        reveal(durationLabel, in: app, name: "route-terug")
        XCTAssertTrue(durationLabel.label.contains("min"))

        let redPref = app.buttons["Tot rood"]
        if redPref.waitForExistence(timeout: 5) && redPref.isHittable {
            redPref.tap()
        }
        capture("07-route-geswapt", app: app)
    }

    @MainActor
    func test09_zillertalOfflineDownloadScreen() {
        let app = launchApp(start: "gebied/bbbfaa27816f")
        tapWhenReady(app.buttons["area.offlineButton"], in: app, timeout: 25)
        let download = app.buttons["offline.saveButton"]
        XCTAssertTrue(scrollUntilHittable(download, in: app, timeout: 12))
        XCTAssertEqual(download.label, "Download kaart")
        capture("16-zillertal-download", app: app)
    }

    @MainActor
    func test10_resumeFavoriteOnMap() {
        let app = launchApp(start: "gebied/bbbfaa27816f")
        let favorite = app.buttons["area.favoriteButton"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 25))
        let wasFavorite = favorite.label == "Verwijder uit favorieten"
        if !wasFavorite { favorite.tap() }
        tapWhenReady(app.buttons["area.closeButton"], in: app)
        let resume = app.buttons["map.quickStart"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        XCTAssertTrue(resume.label.contains("Zillertal Arena"))
        capture("17-zillertal-verder", app: app)
        resume.tap()
        XCTAssertTrue(favorite.waitForExistence(timeout: 15))
        XCTAssertEqual(favorite.label, "Verwijder uit favorieten")
        if !wasFavorite { favorite.tap() }
    }

    // MARK: - 4. Skidag-tab, live tabViewBottomAccessory op kaart & Familie-tab

    @MainActor
    func test04_skiDayLiveAccessoryAndFamilyTab() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["map.layersButton"].waitForExistence(timeout: 20), "Kaart laadde niet")

        // Ga naar het Skidag-tabblad en start de opname.
        tapTab(["Skidag"], in: app)
        let startButton = app.buttons["track.startButton"]
        tapWhenReady(startButton, in: app, timeout: 10)
        dismissSystemAlertsIfNeeded()

        let stopButton = app.buttons["track.stopButton"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 15), "Skidag-opname startte niet")
        capture("08-skidag-actief", app: app)

        // Schakel terug naar Kaart en controleer dat de zwevende iOS 26 live accessory zichtbaar is.
        tapTab(["Kaart"], in: app)
        let accessoryStop = app.buttons["accessory.trackStopButton"]
        XCTAssertTrue(accessoryStop.waitForExistence(timeout: 10), "iOS 26 live opname-accessory verscheen niet boven tabbalk")
        capture("08b-kaart-met-live-accessory", app: app)

        // Stop de opname direct vanuit de live accessory.
        accessoryStop.tap()
        XCTAssertFalse(accessoryStop.waitForExistence(timeout: 3), "Live opname-accessory verdween niet na stoppen")

        // Na het stoppen staat de dagspoor-pil op de kaart. Een tik net naast het kruisje-symbool,
        // binnen de pil, hoort de pil te sluiten en niet door te vallen naar de kaart erachter.
        let closeDayTrack = app.buttons["map.closeDayTrackButton"]
        XCTAssertTrue(closeDayTrack.waitForExistence(timeout: 10), "Dagspoor-pil verscheen niet na stoppen")
        capture("08c-kaart-dagspoor-pil", app: app)
        closeDayTrack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: 12))
            .tap()
        XCTAssertTrue(
            closeDayTrack.waitForNonExistence(timeout: 5),
            "Tik net naast het kruisje sloot de dagspoor-pil niet"
        )

        // Ga naar het Familie-tabblad en vul naam + groepscode in.
        tapTab(["Familie"], in: app)
        let nameField = app.textFields["family.nameField"]
        tapWhenReady(nameField, in: app, timeout: 10)
        nameField.typeText("Lisa")

        let codeField = app.textFields["family.codeField"]
        tapWhenReady(codeField, in: app, timeout: 10)
        codeField.typeText("ABC-123\n")

        let joinButton = app.buttons["family.joinButton"]
        XCTAssertTrue(scrollUntilHittable(joinButton, in: app, timeout: 10), "Knop 'Doe mee' niet zichtbaar")
        XCTAssertTrue(joinButton.isEnabled, "Knop 'Doe mee' hoort actief te zijn met ingevulde code")
        capture("09-familie-tab", app: app)
    }

    // MARK: - 5. Kaartlagen-sheet (#1) en Offline bewaren

    @MainActor
    func test05_mapLayersAndOfflineSave() {
        let app = launchApp()
        tapWhenReady(app.buttons["map.layersButton"], in: app, timeout: 20)

        let appearancePicker = app.segmentedControls["layers.appearancePicker"]
        XCTAssertTrue(appearancePicker.waitForExistence(timeout: 10), "Kaartthema-kiezer niet zichtbaar")
        capture("10-kaartlagen-sheet", app: app)

        // Schakel kaartthema naar Donker en weer terug naar Automatisch.
        appearancePicker.buttons["Donker"].tap()
        appearancePicker.buttons["Automatisch"].tap()
        tapWhenReady(app.buttons["layers.closeButton"], in: app, timeout: 8)

        // Open Bewaard-tab en controleer secties.
        tapTab(["Bewaard"], in: app)
        XCTAssertTrue(
            app.staticTexts["Offline kaarten"].waitForExistence(timeout: 10),
            "Bewaard-tab toonde de sectie Offline kaarten niet"
        )
        capture("10b-bewaard-tab", app: app)
    }

    // MARK: - 6. Plekken op de berg, fonetisch zoeken (Paznauner Thaya) & bewaren

    @MainActor
    func test06_mountainPlacesPhoneticSearchAndFavoritePlace() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open Plekken-tab en activeer het filter 'Op de berg'.
        let tabPicker = app.segmentedControls["area.tabPicker"]
        XCTAssertTrue(scrollUntilHittable(tabPicker, in: app, timeout: 10), "Tab-kiezer niet zichtbaar")
        let placesSegment = tabPicker.buttons["Plekken"]
        XCTAssertTrue(placesSegment.waitForExistence(timeout: 10), "Plekken-tab ontbreekt")
        placesSegment.tap()

        let onSlopeChip = app.buttons["Filter op Op de berg"]
        // De tabtitel blijft gelijk tijdens het laden. Het filter verschijnt zodra er plekken zijn.
        tapWhenReady(onSlopeChip, in: app, timeout: 25)
        XCTAssertTrue(
            app.buttons["Filter Op de berg, actief"].waitForExistence(timeout: 5),
            "Filter 'Op de berg' werd niet actief"
        )
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "area.place.")).firstMatch
        reveal(result, in: app, name: "gefilterde-plekken")
        capture("11-plekken-op-de-berg", app: app)

        // Zoek fonetisch naar "paznauner taja" via de Zoeken-tab en bewaar Paznauner Thaya als favoriet.
        tapWhenReady(app.buttons["area.searchButton"], in: app, timeout: 10)
        typeInSearch("paznauner taja", in: app)

        let thayaResult = app.buttons["search.poi.Paznauner Thaya"].firstMatch
        tapWhenReady(thayaResult, in: app, timeout: 15)
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Route hierheen")).firstMatch.waitForExistence(timeout: 15),
            "Plek-detailscherm voor Paznauner Thaya opende niet"
        )
        tapWhenReady(app.buttons["poi.favoriteButton"], in: app, timeout: 8)
        capture("12-paznauner-thaya-favoriet", app: app)
    }

    // MARK: - 7. Vraag de berg (Generative UI-chips, natuurlijke vraag & directe kaartactie)

    @MainActor
    func test07_vraagDeBergChipsAndNaturalQuestion() {
        let app = launchApp(start: "gebied/7c2f2690d339")
        XCTAssertTrue(app.buttons["area.routeButton"].waitForExistence(timeout: 25), "Ischgl laadde niet")

        // Open Zoeken en tik op de eerste snelle piste-chip (Nog niet geskied of Blauwe pistes).
        tapWhenReady(app.buttons["area.searchButton"], in: app, timeout: 10)
        let unskiedChip = app.buttons["genui.chip.unskied"]
        let blueChip = app.buttons["genui.chip.blue"]
        let firstPisteChip = unskiedChip.waitForExistence(timeout: 8) ? unskiedChip : blueChip
        tapWhenReady(firstPisteChip, in: app, timeout: 10)

        // Controleer de gegenereerde samenvatting, pistelijst en vervolg-chips.
        let summaryCard = app.otherElements["genui.summaryCard"].exists
            ? app.otherElements["genui.summaryCard"]
            : app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "pistes")).firstMatch
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 10), "Gegenereerde samenvatting verscheen niet")
        let firstGeneratedRun = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "genui.run.")).firstMatch
        XCTAssertTrue(firstGeneratedRun.waitForExistence(timeout: 10), "Gegenereerde pistelijst ontbreekt")
        capture("13-vraag-de-berg-chip", app: app)

        // Wis het resultaat en stel een vrije Nederlandse vraag.
        tapWhenReady(app.buttons["genui.clearButton"], in: app, timeout: 10)
        typeInSearch("Welke rode pistes zijn er?", in: app)
        tapWhenReady(app.buttons["genui.askQueryButton"], in: app, timeout: 10)

        let generatedRedRun = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "genui.run.")).firstMatch
        XCTAssertTrue(generatedRedRun.waitForExistence(timeout: 12), "Vraag-de-berg toonde geen rode pistes")
        capture("14-vraag-de-berg-vraag", app: app)

        // Tik op een gegenereerde piste en controleer dat het piste-detailscherm direct opent.
        tapWhenReady(generatedRedRun, in: app, timeout: 10)
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15), "Tik op gegenereerde piste opende geen detailweergave")
    }

    // MARK: - 8. Bewaard › Over de Skikaart: privacybeleid en hulp bereikbaar

    @MainActor
    func test08_savedTabShowsPrivacyAndSupportLinks() {
        let app = launchApp()
        tapTab(["Bewaard"], in: app)
        XCTAssertTrue(app.navigationBars["Bewaard"].waitForExistence(timeout: 10), "Bewaard opende niet")
        // De links staan onderaan en bestaan pas na scrollen. Zoeken in alle elementen (.any) schrijft per element
        // logregels weg en liep daarop vast, dus zoek alleen links en scroll meteen.
        let privacy = app.links["about.privacy"]
        let support = app.links["about.support"]
        XCTAssertTrue(scrollUntilHittable(privacy, in: app, timeout: 2, maxSwipes: 8), "Link naar het privacybeleid is niet bereikbaar")
        XCTAssertTrue(scrollUntilHittable(support, in: app, timeout: 5, maxSwipes: 8), "Link naar hulp & contact is niet bereikbaar")
        capture("15-bewaard-over-de-skikaart", app: app)
        let sources = app.buttons["about.sources"]
        XCTAssertTrue(scrollUntilHittable(sources, in: app, timeout: 8))
        sources.tap()
        XCTAssertTrue(app.navigationBars["Bronnen en licenties"].waitForExistence(timeout: 8))
        capture("15b-bronnen", app: app)
    }

    // MARK: - 13. Pistekiezer: vegen, details en terug

    @MainActor
    func test13_pistekiezerVegenDetailsEnTerug() {
        let app = launchApp(start: "gebied/7c2f2690d339/pistekiezer/26")
        let carousel = app.descendants(matching: .any).matching(identifier: "picker.carousel").firstMatch
        XCTAssertTrue(carousel.waitForExistence(timeout: 25), "Pistekiezer verscheen niet")
        capture("13-pistekiezer", app: app)

        // Veeg naar de volgende piste: de waarde (naam van de gekozen piste) verandert.
        let before = carousel.value as? String ?? ""
        XCTAssertFalse(before.isEmpty, "Carrousel heeft geen gekozen piste")
        // Geen drift: de carrousel opent op de gekozen piste en blijft daar even staan.
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(carousel.value as? String ?? "", before, "Gekozen piste verschoof na het openen")
        swipeToOtherRun(carousel, from: before)

        // Tik op het middelste kaartje: pistedetails.
        carousel.tap()
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15), "Tik op de carrousel opende geen pistedetails")

        // Sleep de sheet omlaag via zijn navigatiebalk (de titel zit daarin); de lijst eronder zou meescrollen.
        // Vastpakken en naar de onderrand trekken zoals een vinger: een korte `swipeDown()` liet de sheet
        // in CI soms onbewogen op halve hoogte staan.
        let sheetBar = app.navigationBars.firstMatch
        XCTAssertTrue(sheetBar.waitForExistence(timeout: 5), "Navigatiebalk van de details ontbreekt")
        let grab = sheetBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        grab.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(carousel.waitForExistence(timeout: 10), "Carrousel kwam niet terug na het wegvegen van de details")

        app.buttons["picker.closeButton"].tap()
        let gone = NSPredicate(format: "exists == false")
        let goneExpectation = XCTNSPredicateExpectation(predicate: gone, object: carousel)
        XCTAssertEqual(XCTWaiter().wait(for: [goneExpectation], timeout: 5), .completed, "Pistekiezer sloot niet met de sluitknop")
    }

    // MARK: - 14. Pistekiezer: opnieuw openen begint bij de aangetikte piste

    @MainActor
    func test14_pistekiezerOpnieuwOpenenToontNieuwePiste() {
        let app = launchApp(start: "gebied/7c2f2690d339/pistekiezer/26")
        let carousel = app.descendants(matching: .any).matching(identifier: "picker.carousel").firstMatch
        XCTAssertTrue(carousel.waitForExistence(timeout: 25), "Pistekiezer verscheen niet")
        let first = carousel.value as? String ?? ""
        XCTAssertFalse(first.isEmpty, "Carrousel heeft geen gekozen piste")

        // Veeg naar een andere piste en sluit de kiezer daar.
        swipeToOtherRun(carousel, from: first)
        let previous = carousel.value as? String ?? ""
        app.buttons["picker.closeButton"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: carousel)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Pistekiezer sloot niet met de sluitknop")

        // Open piste 26 opnieuw: de kiezer moet op 26 staan, niet op de piste van de vorige keer.
        app.open(URL(string: "skikaart://gebied/7c2f2690d339/pistekiezer/26")!)
        XCTAssertTrue(carousel.waitForExistence(timeout: 25), "Pistekiezer verscheen niet opnieuw")
        let reopened = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", first), object: carousel)
        XCTAssertEqual(
            XCTWaiter().wait(for: [reopened], timeout: 10), .completed,
            "Kiezer opende op \(carousel.value as? String ?? "?") in plaats van \(first) (vorige keer: \(previous))")
        // En hij blijft daar: geen sprong terug naar de vorige piste.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(carousel.value as? String ?? "", first, "Kiezer sprong terug naar de vorige piste")
        capture("14-pistekiezer-opnieuw", app: app)
    }

    // MARK: - 15. Pistekiezer: na sluiten een andere piste openen zonder het gebied te herladen

    @MainActor
    func test15_pistekiezerNaSluitenAnderePisteInBeeld() {
        let app = launchApp(start: "gebied/7c2f2690d339/pistekiezer/26")
        let carousel = app.descendants(matching: .any).matching(identifier: "picker.carousel").firstMatch
        XCTAssertTrue(carousel.waitForExistence(timeout: 25), "Pistekiezer verscheen niet")
        let piste26 = carousel.value as? String ?? ""
        XCTAssertFalse(piste26.isEmpty, "Carrousel heeft geen gekozen piste")

        // Veeg naar een andere piste en sluit de kiezer daar.
        swipeToOtherRun(carousel, from: piste26)
        let previous = carousel.value as? String ?? ""
        app.buttons["picker.closeButton"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: carousel)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "Pistekiezer sloot niet met de sluitknop")

        // Open piste 26 via zoeken (geen herladen van het gebied) en sleep de details omlaag: de kiezer opent.
        tapTab(["Zoeken", "Search"], in: app)
        typeInSearch("26", in: app)
        tapWhenReady(app.buttons["search.run.26"].firstMatch, in: app, timeout: 15)
        XCTAssertTrue(app.buttons["run.routeButton"].waitForExistence(timeout: 15), "Pistedetails openden niet")
        let sheetBar = app.navigationBars.firstMatch
        XCTAssertTrue(sheetBar.waitForExistence(timeout: 5), "Navigatiebalk van de details ontbreekt")
        let grab = sheetBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
        grab.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .default, thenHoldForDuration: 0)
        XCTAssertTrue(carousel.waitForExistence(timeout: 10), "Pistekiezer verscheen niet na het wegvegen van de details")

        // Het kaartje in het midden moet 26 zijn, niet de piste van de vorige keer.
        Thread.sleep(forTimeInterval: 2)
        capture("15-pistekiezer-na-sluiten", app: app)
        XCTAssertEqual(
            carousel.value as? String ?? "", piste26,
            "Kiezer toonde \(carousel.value as? String ?? "?") in plaats van \(piste26) (vorige keer: \(previous))")
    }
}

extension SkikaartUITests {
    @MainActor
    func test16_emergencySheetAndReturnPoint() {
        let map = launchApp(start: "kaart/47.237,12.124,13.7")
        tapWhenReady(map.buttons["map.safety"], in: map)
        // Nooit een noodnummer bellen, ook niet via de simulator.
        XCTAssertTrue(map.buttons["rescue.112"].waitForExistence(timeout: 10))
        XCTAssertTrue(map.buttons["rescue.140"].exists)
        capture("18-noodscherm", app: map)
        map.terminate()

        let area = "gebied/bbbfaa27816f"
        let lift = launchApp(start: area + "/lift/sa34341a3c6")
        tapWhenReady(lift.buttons["return.set"], in: lift, timeout: 35)
        tapWhenReady(lift.buttons["Bewaar op deze iPhone"], in: lift, timeout: 8)
        XCTAssertTrue(lift.buttons["return.set"].waitForExistence(timeout: 5))
        lift.terminate()

        let overview = launchApp(start: area)
        let button = overview.buttons["return.route"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 25))
        XCTAssertTrue(button.label.contains("Isskogelbahn"))
        tapWhenReady(button, in: overview)
        XCTAssertTrue(overview.buttons["route.toButton"].waitForExistence(timeout: 20))
        capture("19-terugpunt", app: overview)
    }
}

extension SkikaartUITests {
    /// Haalt een groot gebied echt op bij de kaartaanbieders. Alleen op verzoek, om hun servers te ontzien:
    /// kies deze test als filter in de workflow, dan zet het script REAL_DOWNLOAD.
    @MainActor
    func test17_realDownloadOfLargeResort() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["REAL_DOWNLOAD"] == "1", "Alleen op verzoek")
        let app = launchApp(start: "gebied/1eeb56a80185")
        tapWhenReady(app.buttons["area.offlineButton"].firstMatch, in: app, timeout: 40)
        tapWhenReady(app.buttons["offline.saveButton"], in: app, timeout: 15)
        Thread.sleep(forTimeInterval: 8)
        capture("20-kitzski-bezig", app: app)
        // Even naar een andere app en terug: de download moet doorgaan.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 10)
        app.activate()
        let failed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "niet helemaal gelukt")).firstMatch
        let done = app.staticTexts["Offline bewaard"]
        let deadline = Date().addingTimeInterval(600)
        while !done.exists && !failed.exists && Date() < deadline { Thread.sleep(forTimeInterval: 3) }
        capture("21-kitzski-klaar", app: app)
        XCTAssertTrue(done.exists, failed.exists ? failed.label : "Download niet klaar binnen 10 minuten")
        tapWhenReady(app.buttons["offline.check"], in: app, timeout: 15)
        XCTAssertTrue(app.staticTexts["Lokaal gecontroleerd"].waitForExistence(timeout: 30))
        app.terminate()

        // Een bewaard gebied opent zonder melding over de verbinding.
        let again = launchApp(start: "gebied/1eeb56a80185")
        XCTAssertTrue(again.buttons["area.routeButton"].waitForExistence(timeout: 30))
        XCTAssertFalse(again.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Geen verbinding")).firstMatch.exists)
        capture("22-kitzski-bewaard", app: again)
    }
}

extension SkikaartUITests {
    @MainActor
    private func captureScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func test18_pauseAndResumeSkiDay() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["map.layersButton"].waitForExistence(timeout: 20), "Kaart laadde niet")
        tapTab(["Skidag"], in: app)
        tapWhenReady(app.buttons["track.startButton"], in: app, timeout: 10)
        dismissSystemAlertsIfNeeded()

        // Pauzeren en de teller stilzetten op het Skidag-tabblad.
        tapWhenReady(app.buttons["track.pauseButton"], in: app, timeout: 15)
        dismissSystemAlertsIfNeeded()
        let resume = app.buttons["track.resumeButton"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "Skidag ging niet op pauze")
        let clock = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Duur · ")).firstMatch
        XCTAssertTrue(clock.exists)
        let frozen = clock.label
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(clock.label, frozen, "De teller liep door tijdens de pauze")
        XCTAssertTrue(app.buttons["track.stopButton"].exists)
        capture("23-skidag-pauze", app: app)

        // Hervatten vanaf de balk boven de kaart.
        tapTab(["Kaart"], in: app)
        let toggle = app.buttons["accessory.trackPauseButton"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.label, "Hervat skidag")
        capture("24-kaart-pauze", app: app)
        toggle.tap()
        XCTAssertTrue(app.buttons["Pauzeer skidag"].waitForExistence(timeout: 5), "Hervatten vanaf de kaart lukte niet")

        // Pauzeren in het Dynamic Island, zonder de app te openen.
        // Op een drukke testmachine breekt iOS het tekenen van alle widgets soms af en probeert het later opnieuw.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        captureScreen("25-eiland-compact")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let pause = springboard.buttons["Pauzeer skidag"].firstMatch
        var found = false
        for attempt in 0..<4 where !found {
            if attempt > 0 {
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 2)
            }
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
            found = pause.waitForExistence(timeout: 15)
        }
        captureScreen("26-eiland-knop")
        XCTAssertTrue(found, "Pauzeknop ontbreekt in het Dynamic Island")
        pause.tap()
        // iOS klapt het eiland soms al in voordat de knop is bijgewerkt. Open het dan opnieuw om de knop te zien.
        let resumeInIsland = springboard.buttons["Hervat skidag"].firstMatch
        var paused = resumeInIsland.waitForExistence(timeout: 15)
        for _ in 0..<2 where !paused {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
            paused = resumeInIsland.waitForExistence(timeout: 15)
        }
        XCTAssertTrue(paused, "Pauzeren in het Dynamic Island lukte niet")
        captureScreen("27-eiland-pauze")

        app.activate()
        XCTAssertTrue(app.buttons["Hervat skidag"].waitForExistence(timeout: 10), "De app nam de pauze niet over")
        tapTab(["Skidag"], in: app)
        tapWhenReady(app.buttons["track.stopButton"], in: app, timeout: 10)
        XCTAssertTrue(app.buttons["track.startButton"].waitForExistence(timeout: 10), "Stoppen vanuit de pauze lukte niet")
    }

    // MARK: - 19. Skidag: records en extra statistieken van een voorbeelddag

    @MainActor
    func test19_skiDayStatistics() {
        let app = launchApp(start: "skidag")
        let record = app.buttons["track.record.bestDay"]
        reveal(record, in: app, name: "records")
        capture("28-records", app: app)
        record.tap()

        // Deze dag heeft alle records, dus het blok staat ook in het dagoverzicht.
        for (id, name) in [
            ("dayDetail.elevationChart", "29-hoogtegrafiek"),
            ("dayDetail.timeSplit", "30-tijdverdeling"),
            ("dayDetail.colorShares", "31-pistekleuren"),
            ("dayDetail.best.fastest", "32-beste-afdalingen"),
            ("dayDetail.areaProgress", "33-vergelijking-en-gebied"),
        ] {
            scrollSlowly(to: id, name: name, in: app)
        }
    }

    /// Scrolt in kleine stukken, anders schiet een blok tussen twee vegen door uit beeld.
    @MainActor
    @discardableResult
    private func scrollSlowly(to id: String, name: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        for _ in 0..<12 where !(element.exists && element.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let visible = element.waitForExistence(timeout: 10) && element.isHittable
        capture(visible ? name : "ontbreekt-" + name, app: app)
        XCTAssertTrue(visible, "Niet zichtbaar: " + name)
        return element
    }

    /// Vraagt echte toegang aan Apple Gezondheid in de simulator, zet er fictieve metingen in en leest die terug.
    @MainActor
    func test20_appleHealth() {
        let app = launchApp(start: "skidag", extraArguments: ["-gezondheidProef", "YES"])
        let record = app.buttons["track.record.bestDay"]
        reveal(record, in: app, name: "records")
        record.tap()
        let connect = scrollSlowly(to: "dayDetail.health.connect", name: "34-gezondheid-koppelen", in: app)
        connect.tap()

        allowHealth(in: app, shot: "35-gezondheid") {
            let retry = app.buttons["Probeer opnieuw"].firstMatch
            guard retry.exists else { return }
            capture("35-gezondheid-mislukt", app: app)
            retry.tap()
            XCTAssertTrue(connect.waitForExistence(timeout: 10), "Koppelen kan niet opnieuw")
            connect.tap()
        }
        let figures = app.descendants(matching: .any).matching(identifier: "dayDetail.health.figures").firstMatch
        if !figures.waitForExistence(timeout: 15) {
            capture("36c-gezondheid-vervolg", app: app)
            print(app.debugDescription)
        }

        scrollSlowly(to: "dayDetail.health.chart", name: "37-hartslag", in: app)
        XCTAssertTrue(figures.label.contains("kcal"), "Verbruik ontbreekt: " + figures.label)
    }

    @MainActor
    private func allowHealth(in app: XCUIApplication, shot: String, again: () -> Void = {}) {
        // Het toestemmingsscherm is van iOS en volgt de taal van de simulator.
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"]
        // Op een verse simulator moet de Gezondheid-dienst eerst nog opstarten. Duurt dat te lang, dan breekt iOS
        // de aanvraag af en biedt de app aan om het opnieuw te proberen.
        var sheet = all.waitForExistence(timeout: 40)
        if !sheet {
            again()
            sheet = all.waitForExistence(timeout: 120)
        }
        capture(shot + "-toestemming", app: app)
        if !sheet { print(app.debugDescription) }
        XCTAssertTrue(sheet, "Toestemmingsscherm van Gezondheid niet gevonden")
        all.tap()
        // De knop staat onderaan het scherm.
        let allow = app.buttons["UIA.Health.Allow.Button"]
        for _ in 0..<4 where !(allow.exists && allow.isHittable) { app.swipeUp() }
        capture(shot + "-alles-aan", app: app)
        if !allow.exists { print(app.debugDescription) }
        XCTAssertTrue(allow.isHittable, "Knop om toe te staan niet gevonden")
        allow.tap()
        // Vanaf iOS 27 kies je daarna tussen de laatste 30 dagen en alles.
        let everything = app.staticTexts["All Recorded Data and Future Data"]
        if everything.waitForExistence(timeout: 10) {
            everything.tap()
            capture(shot + "-hoeveel", app: app)
            app.buttons["Allow"].tap()
        }
    }

    /// Zonder echte Watch kan de training niet starten. De schakelaar en de toestemming zijn wel te testen.
    @MainActor
    func test21_watchWorkoutSwitch() {
        let app = launchApp(start: "skidag", extraArguments: ["-watchProef", "YES"])
        let row = app.switches["track.watchWorkout"].firstMatch
        reveal(row, in: app, name: "training op Watch")
        capture("38-watch-training-uit", app: app)
        let control = row.switches.firstMatch
        (control.exists ? control : row).tap()
        allowHealth(in: app, shot: "39-watch-training")
        let on = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: row)
        let result = XCTWaiter().wait(for: [on], timeout: 20)
        capture("40-watch-training-aan", app: app)
        XCTAssertEqual(result, .completed, "Schakelaar gaat niet aan: \(String(describing: row.value))")
    }
}

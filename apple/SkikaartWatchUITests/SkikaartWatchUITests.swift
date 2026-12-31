import XCTest

/// Start een echte trainingssessie in de Watch-simulator. Die levert zelf een gesimuleerde hartslag.
final class SkikaartWatchUITests: XCTestCase {
    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func find(_ id: String, in app: XCUIApplication, seconds: TimeInterval = 5) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        _ = element.waitForExistence(timeout: seconds)
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        return element
    }

    @MainActor
    func test01_workoutMeasuresHeartRateAndIsSaved() {
        continueAfterFailure = false
        let app = launch("training")
        capture("01-start")

        let access = find("watch.workout.access", in: app, seconds: 15)
        if !access.exists { print(app.debugDescription) }
        XCTAssertTrue(access.exists, "Knop voor toegang ontbreekt")
        capture("02-toegang")
        access.tap()
        allowHealth(in: app)

        let pulse = app.descendants(matching: .any).matching(identifier: "watch.workout.pulse").firstMatch
        let began = Date()
        if !pulse.waitForExistence(timeout: 20) { capture("04-geen-training"); print(app.debugDescription) }
        XCTAssertTrue(pulse.exists, "Training is niet gestart")
        let measured = expectation(for: NSPredicate(format: "value MATCHES %@", "[0-9]+ per minuut"), evaluatedWith: pulse)
        if XCTWaiter().wait(for: [measured], timeout: 60) != .completed { print(app.debugDescription) }
        for _ in 0..<6 where !pulse.isHittable { app.swipeDown() }
        capture("05-hartslag")
        XCTAssertTrue((pulse.value as? String ?? "").contains("per minuut"), "Geen hartslag: \(String(describing: pulse.value))")

        // Een training korter dan een minuut bewaart de app niet.
        let rest = 65 - Date().timeIntervalSince(began)
        if rest > 0 { Thread.sleep(forTimeInterval: rest) }
        showControls(in: app)
        capture("05-knoppen")
        find("watch.workout.stop", in: app).tap()
        let confirm = app.buttons["Stop training"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Bevestiging ontbreekt")
        capture("06-stoppen")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10), "Het bevestigingsvenster blijft staan")
        let saved = app.staticTexts["Training bewaard in Gezondheid."]
        if !saved.waitForExistence(timeout: 30) { print(app.debugDescription) }
        capture("07-bewaard")
        XCTAssertTrue(saved.exists, "Training is niet bewaard")
        // De gestopte training start niet vanzelf opnieuw.
        XCTAssertFalse(pulse.exists)
        XCTAssertTrue(find("watch.workout.start", in: app).isHittable, "Opnieuw starten is niet bereikbaar")
        capture("08-opnieuw")
    }

    /// Draait door alle schermen en kijkt of de knoppen opzij staan.
    @MainActor
    func test02_pagesFollowTheCrownAndControlsAreAside() {
        continueAfterFailure = false
        let app = launch("training")
        let access = app.descendants(matching: .any).matching(identifier: "watch.workout.access").firstMatch
        if access.waitForExistence(timeout: 10) {
            access.tap()
            allowHealth(in: app)
        }
        for (index, name) in ["run", "today", "heights", "heart", "family"].enumerated() {
            let page = app.descendants(matching: .any).matching(identifier: "watch.page." + name).firstMatch
            _ = page.waitForExistence(timeout: 10)
            for _ in 0..<4 where !(page.exists && page.isHittable) { app.swipeUp() }
            XCTAssertTrue(page.exists && page.isHittable, "Scherm ontbreekt: " + name)
            if name == "heart" {
                let average = app.descendants(matching: .any).matching(identifier: "watch.heart.average").firstMatch
                XCTAssertTrue(average.waitForExistence(timeout: 10), "Gemiddelde hartslag ontbreekt")
                let measured = expectation(for: NSPredicate(format: "value MATCHES %@", "[0-9]+"), evaluatedWith: average)
                let result = XCTWaiter().wait(for: [measured], timeout: 60)
                XCTAssertEqual(result, .completed, "Geen gemiddelde hartslag: \(String(describing: average.value))")
            }
            // Wacht tot het scherm stilstaat.
            Thread.sleep(forTimeInterval: 1.5)
            capture("1\(index)-" + name)
        }
        XCTAssertFalse(app.buttons["Stop"].firstMatch.isHittable, "Stop staat tussen de cijfers")
        showControls(in: app)
        capture("20-knoppen")
        XCTAssertTrue(app.buttons["Pauze"].firstMatch.isHittable, "Pauze is niet bereikbaar")
        endWorkout(in: app)
        for _ in 0..<4 where !app.buttons["Stop"].firstMatch.isHittable { app.swipeDown() }
        app.buttons["Stop"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop opname"].firstMatch.waitForExistence(timeout: 10), "Stoppen vraagt geen bevestiging")
        capture("21-stop-bevestigen")
    }

    @MainActor
    func test03_withoutRecordingTheDayOffersStart() {
        continueAfterFailure = false
        let app = launch("vandaag")
        let page = app.descendants(matching: .any).matching(identifier: "watch.page.today").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 20), "Vandaag ontbreekt")
        capture("30-vandaag")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "watch.page.run").firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "watch.page.controls").firstMatch.exists)
        let start = app.buttons["Start skidag"].firstMatch
        XCTAssertTrue(start.exists && start.isHittable, "Start skidag staat niet meteen in beeld")
        start.tap()
        XCTAssertTrue(app.buttons["Start opname"].firstMatch.waitForExistence(timeout: 10), "Starten vraagt geen bevestiging")
        capture("31-start")
    }

    /// Loopt er nog een training als een volgende test de app afsluit, dan start watchOS de app zelf weer op.
    /// Dat botst met het starten door de test.
    @MainActor
    private func endWorkout(in app: XCUIApplication) {
        find("watch.workout.stop", in: app).tap()
        let confirm = app.buttons["Stop training"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Bevestiging ontbreekt")
        confirm.tap()
        let notice = app.descendants(matching: .any).matching(identifier: "watch.workout.notice").firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 30), "Training is niet gestopt")
    }

    /// Na een minuut is de voorbeeldafdaling klaar. De Watch springt dan vanzelf naar het overzicht.
    @MainActor
    func test04_overviewAppearsAfterARun() {
        continueAfterFailure = false
        let app = launch("afdaling")
        let access = app.descendants(matching: .any).matching(identifier: "watch.workout.access").firstMatch
        if access.waitForExistence(timeout: 5) {
            access.tap()
            allowHealth(in: app)
        }
        let overview = app.descendants(matching: .any).matching(identifier: "watch.run.done").firstMatch
        let today = app.descendants(matching: .any).matching(identifier: "watch.page.today").firstMatch
        if !overview.exists {
            for _ in 0..<3 where !(today.exists && today.isHittable) { app.swipeUp() }
            capture("50-ander-scherm")
        }
        let shown = expectation(for: NSPredicate(format: "exists == true AND isHittable == true"), evaluatedWith: overview)
        if XCTWaiter().wait(for: [shown], timeout: 100) != .completed { print(app.debugDescription) }
        Thread.sleep(forTimeInterval: 1.5)
        capture("51-na-afdaling")
        XCTAssertTrue(overview.exists && overview.isHittable, "Overzicht komt niet vanzelf in beeld")
        XCTAssertEqual(overview.label, "Laatste afdaling: Piste 26 · rood")
        let pulse = app.descendants(matching: .any).matching(identifier: "watch.run.pulse").firstMatch
        XCTAssertTrue(pulse.exists, "Hartslag van de afdaling ontbreekt")
        XCTAssertNotNil(Int(pulse.value as? String ?? ""), "Geen getal: \(String(describing: pulse.value))")
        showControls(in: app)
        endWorkout(in: app)
    }

    /// Met de bundel-ID start de test de app zelf. Starten via Xcode liep op de Watch-simulator vast.
    @MainActor
    private func launch(_ sample: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "nl.skikaart.app.watchkitapp")
        app.launchArguments = ["-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL", "-skiStoreSample", sample]
        app.launch()
        return app
    }

    @MainActor
    private func showControls(in app: XCUIApplication) {
        let controls = app.descendants(matching: .any).matching(identifier: "watch.page.controls").firstMatch
        for _ in 0..<3 where !(controls.exists && controls.isHittable) {
            app.swipeRight()
            Thread.sleep(forTimeInterval: 1)
        }
        if !(controls.exists && controls.isHittable) { print(app.debugDescription) }
        XCTAssertTrue(controls.exists && controls.isHittable, "Knoppen niet bereikbaar")
    }

    /// Het toestemmingsscherm is van watchOS en hoort bij het beginscherm, niet bij de app.
    /// De stappen verschillen per versie, dus elke stap komt in het logboek.
    @MainActor
    private func allowHealth(in app: XCUIApplication) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.Carousel")
        let words = ["Review", "Next", "Continue", "Done", "Allow", "Bekijk", "Controleer", "Volgende", "Ga door", "Gereed", "Sta toe"]
        let everything = NSPredicate(format: "label BEGINSWITH 'All ' OR label BEGINSWITH 'Alle ' OR label BEGINSWITH 'Select All'")
        var chosen: Set<String> = []
        Thread.sleep(forTimeInterval: 4)
        for step in 1...20 {
            if app.descendants(matching: .any).matching(identifier: "watch.workout.pulse").firstMatch.exists { return }
            capture(String(format: "03-gezondheid-%02d", step))
            print("GEZONDHEID STAP \(step)\n" + system.debugDescription)
            let off = system.switches.allElementsBoundByIndex.first { $0.isHittable && ($0.value as? String) == "0" }
            let all = system.descendants(matching: .any).matching(everything).allElementsBoundByIndex
                .first { $0.isHittable && !chosen.contains($0.label) }
            // Onderaan staat geen knop maar een rij met tekst.
            let button = system.descendants(matching: .any)
                .matching(NSPredicate(format: "label IN %@ AND enabled == true", words))
                .allElementsBoundByIndex.last { $0.isHittable }
            if let all {
                chosen.insert(all.label)
                all.tap()
            } else if let off {
                off.tap()
            } else if let button {
                button.tap()
                // Het volgende scherm heeft dezelfde schakelaar opnieuw, nu voor lezen.
                chosen = []
            } else {
                system.swipeUp()
            }
            Thread.sleep(forTimeInterval: 2)
        }
    }
}

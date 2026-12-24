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
        // Met de bundel-ID start de test de app zelf. Starten via Xcode liep op de Watch-simulator vast.
        let app = XCUIApplication(bundleIdentifier: "nl.skikaart.app.watchkitapp")
        app.launchArguments = ["-AppleLanguages", "(nl)", "-AppleLocale", "nl_NL", "-skiStoreSample", "training"]
        app.launch()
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
        find("watch.workout.stop", in: app).tap()
        let confirm = app.buttons["Stop training"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Bevestiging ontbreekt")
        capture("06-stoppen")
        confirm.tap()
        let saved = app.staticTexts["Training bewaard in Gezondheid."]
        if !saved.waitForExistence(timeout: 30) { print(app.debugDescription) }
        capture("07-bewaard")
        XCTAssertTrue(saved.exists, "Training is niet bewaard")
        // De gestopte training start niet vanzelf opnieuw.
        XCTAssertFalse(pulse.exists)
        XCTAssertTrue(find("watch.workout.start", in: app).exists, "Opnieuw starten ontbreekt")
        capture("08-opnieuw")
    }

    /// Het toestemmingsscherm is van watchOS. De namen verschillen per versie, dus elke stap komt in het logboek.
    @MainActor
    private func allowHealth(in app: XCUIApplication) {
        let words = ["Review", "Bekijk", "Controleer", "All Requested Data", "Alle gevraagde gegevens", "Turn On All", "Zet alles aan",
                     "Next", "Volgende", "Continue", "Ga door", "Done", "Gereed", "Allow", "Sta toe"]
        Thread.sleep(forTimeInterval: 4)
        for step in 1...14 {
            if app.descendants(matching: .any).matching(identifier: "watch.workout.pulse").firstMatch.exists { return }
            capture("03-gezondheid-\(step)")
            print("GEZONDHEID STAP \(step)\n" + app.debugDescription)
            let choices = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@ AND enabled == true", words))
            let visible = choices.allElementsBoundByIndex.last { $0.isHittable }
            if let visible { visible.tap() } else { app.swipeUp() }
            Thread.sleep(forTimeInterval: 2)
        }
    }
}

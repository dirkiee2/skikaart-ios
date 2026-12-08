# App Store-release Skikaart — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** De Skikaart (v2.5.0, al werkend via TestFlight) klaarmaken voor en insturen naar de App Store-review.

**Architecture:** De bouw-, onderteken- en uploadketen werkt al (`native-testflight.yml`, 13 geslaagde runs). Dit plan vult de gaten die Apple bij de review of upload controleert: privacymanifesten, een privacybeleid dat in de app bereikbaar is, aantoonbaar wisbare familiegegevens, schermafbeeldingen in App Store-formaat en de metadata/reviewnotities. De laatste taak is handwerk in App Store Connect.

**Tech Stack:** SwiftUI (iOS 26), XcodeGen (`apple/project.yml`), Swift Testing, XCUITest, GitHub Actions (macOS-runner), App Store Connect.

**Spec:** Er is geen apart spec-document; dit plan volgt de release-checklist uit het gesprek van 2026-12-08 (samengevat onder *Global Constraints*).

## Global Constraints

- iOS 26.0+, Swift 6 met `SWIFT_STRICT_CONCURRENCY: complete`, native Liquid Glass (`docs/liquid-glass/SKILL.md`); `npm run lint:glass` moet 0 errors en 0 warnings geven.
- Nooit `shared/`, `apple/Skikaart.xcodeproj` of `apple/Skikaart/Resources/SkiCore.js` bewerken of committen.
- Swift bouwt alleen op macOS: in deze Linux-container draai je `npm run build:core`, `npm run typecheck`, `npm test`, `npm run lint:glass`; Swift-tests en XCUITests worden bewezen door de `ios.yml`-run op de gepushte branch.
- Werkbranch: `claude/great-gates-71d1x3`. Geen PR zonder expliciete vraag van de gebruiker.
- Alle gebruikerstekst in het Nederlands, in de toon van de bestaande app (je/jij, kort).
- Bundle-ID's blijven `nl.skikaart.app` en `nl.skikaart.app.widgets`; App Group `group.nl.skikaart.app`.
- Privacybeleid-URL: `https://ski-app.skikaart.workers.dev/privacy`; support-URL: `https://ski-app.skikaart.workers.dev/support` (beide gepubliceerd vanuit de web-app-repo, zie Task 2).
- Nieuwe versie: `MARKETING_VERSION: "2.6.0"` (eerste publieke App Store-versie).
- App Store-schermafbeeldingen: iPhone 6,9 inch, 1320×2868 px (portret), PNG, zonder alfakanaal.
- Tekstlimieten App Store Connect: naam ≤ 30, ondertitel ≤ 30, promotietekst ≤ 170, trefwoorden ≤ 100 tekens (komma-gescheiden), beschrijving ≤ 4000.

## Review Focus

1. **Groep verlaten zonder bereik** (op de berg heel gewoon): de gebruiker verwacht dat de app dan zegt dat het niet lukte, in plaats van de groep lokaal te vergeten terwijl naam en locatie op de server blijven staan. → test `leaveKeepsCredentialsWhenServerUnreachable` in Task 3.
2. **Server antwoordt 401/404 op verlaten** (groep of lid al weg): de gebruiker verwacht dat de app de groep gewoon lokaal opruimt, zonder foutmelding en zonder eindeloze herhaalpoging. → test `leaveClearsLocallyWhenServerSaysGone` in Task 3.
3. **Widget-extensie zonder privacymanifest**: Apple meldt ontbrekende redenen per bundel, niet per app; de appex moet zijn eigen manifest hebben. → CI-controle in Task 1, stap 5.
4. **Privacylink in donkere modus en met grote tekst**: de link moet leesbaar en tikbaar blijven. → XCUITest in Task 2 draait licht in `ios.yml` en donker via `native-ui-tests.yml`; `lint:glass` controleert de stijl.
5. **Schermafbeelding met verkeerde afmeting** (simulator kiest stilletjes een ander toestel): App Store Connect weigert die. → afmetingscontrole in het script, Task 4 stap 3.

---

### Task 1: Privacymanifesten voor app en widget

**Files:**
- Create: `apple/Skikaart/PrivacyInfo.xcprivacy`
- Create: `apple/SkikaartWidgetExtension/PrivacyInfo.xcprivacy`
- Modify: `apple/project.yml` (beide targets: `excludes` + expliciete resource, zelfde patroon als `Resources/SkiCore.js`)
- Modify: `.github/workflows/ios.yml` (na stap *SwiftUI-app bouwen voor simulator*)
- Test: `apple/SkikaartTests/PrivacyManifestTests.swift`

**Interfaces:**
- Consumes: niets.
- Produces: `PrivacyInfo.xcprivacy` in `Skikaart.app/` en in `Skikaart.app/PlugIns/SkikaartWidgetExtension.appex/`.

Inhoud (vastgelegd):
- App: `NSPrivacyTracking` = false; `NSPrivacyTrackingDomains` = []; `NSPrivacyAccessedAPITypes` = één item `NSPrivacyAccessedAPICategoryUserDefaults` met redenen `CA92.1` en `1C8F.1`; `NSPrivacyCollectedDataTypes` = `NSPrivacyCollectedDataTypePreciseLocation` en `NSPrivacyCollectedDataTypeName`, elk met `Linked` = true, `Tracking` = false, doel `NSPrivacyCollectedDataTypePurposeAppFunctionality`.
- Widget: `NSPrivacyTracking` = false; `NSPrivacyTrackingDomains` = []; `NSPrivacyCollectedDataTypes` = []; `NSPrivacyAccessedAPITypes` = `NSPrivacyAccessedAPICategoryUserDefaults` met reden `1C8F.1`.

- [ ] **Step 1: Write the failing test** — `@Suite("Privacymanifest") struct PrivacyManifestTests` met:

```swift
@Test("App-manifest verklaart UserDefaults, geen tracking en familiegegevens")
func appManifest() throws {
    let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
    let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    #expect(plist["NSPrivacyTracking"] as? Bool == false)
    let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
    let defaults = try #require(apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" })
    #expect(Set(defaults["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []) == ["CA92.1", "1C8F.1"])
    let types = (plist["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []).compactMap { $0["NSPrivacyCollectedDataType"] as? String }
    #expect(Set(types) == ["NSPrivacyCollectedDataTypePreciseLocation", "NSPrivacyCollectedDataTypeName"])
}
```

(De testbundel draait in de app als host, dus `Bundle.main` is `Skikaart.app`.)

- [ ] **Step 2: Bevestig dat er nog geen manifest is** — Run: `ls apple/Skikaart/PrivacyInfo.xcprivacy` · Expected: `No such file or directory` (de Swift-test zelf faalt pas zichtbaar op CI).
- [ ] **Step 3: Maak beide `.xcprivacy`-bestanden** (XML-plist met bovenstaande inhoud) en voeg ze in `project.yml` toe: pad toevoegen aan `excludes` van `path: Skikaart` resp. `path: SkikaartWidgetExtension`, en als losse source met `buildPhase: resources`.
- [ ] **Step 4: Valideer lokaal**
  Run: `for f in apple/Skikaart/PrivacyInfo.xcprivacy apple/SkikaartWidgetExtension/PrivacyInfo.xcprivacy; do python3 -c "import plistlib,sys;plistlib.load(open(sys.argv[1],'rb'));print('ok',sys.argv[1])" "$f"; done`
  Expected: twee keer `ok …`.
- [ ] **Step 5: CI-controle toevoegen** in `ios.yml`, nieuwe stap *Privacymanifesten aanwezig* direct na de simulator-Release-build:

```bash
APP=build-native/Build/Products/Release-iphonesimulator/Skikaart.app
test -f "$APP/PrivacyInfo.xcprivacy" && test -f "$APP/PlugIns/SkikaartWidgetExtension.appex/PrivacyInfo.xcprivacy"
```

- [ ] **Step 6: Lokale checks** — Run: `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: alles groen, linter 0/0.
- [ ] **Step 7: Commit & push, verifieer CI** — `git add apple/Skikaart/PrivacyInfo.xcprivacy apple/SkikaartWidgetExtension/PrivacyInfo.xcprivacy apple/project.yml apple/SkikaartTests/PrivacyManifestTests.swift .github/workflows/ios.yml && git commit -m "feat: privacymanifesten voor app en widget"` · push · Expected: `ios.yml`-run groen inclusief `PrivacyManifestTests` en de nieuwe controle-stap.

---

### Task 2: Privacybeleid en support bereikbaar in de app

**Files:**
- Modify: `apple/Skikaart/Theme/AppTheme.swift` (`AppConstants`)
- Create: `apple/Skikaart/Views/AboutSection.swift`
- Modify: `apple/Skikaart/Views/SavedView.swift` (laatste `Section` in de `List`, na *Populaire skigebieden*)
- Create: `docs/app-store/privacybeleid.md`
- Test: `apple/SkikaartTests/NewFeaturesTests.swift`, `apple/SkikaartUITests/SkikaartUITests.swift`

**Interfaces:**
- Consumes: niets.
- Produces: `AppConstants.privacyURL: URL`, `AppConstants.supportURL: URL`; `struct AboutSection: View` (geen parameters).

- [ ] **Step 1: Write the failing tests**
  - Unit (in `NewFeaturesTests`): `@Test("Privacy- en support-URL wijzen naar de web-app")` → `#expect(AppConstants.privacyURL.absoluteString == "https://ski-app.skikaart.workers.dev/privacy")` en `#expect(AppConstants.supportURL.absoluteString == "https://ski-app.skikaart.workers.dev/support")`.
  - UI: `func test0N_savedTabShowsPrivacyLink()` (volgende vrije nummer): tik tabblad `Bewaard` via de bestaande tab-helper, scroll omlaag, `XCTAssertTrue(app.links["about.privacy"].waitForExistence(timeout: 10) || app.buttons["about.privacy"].waitForExistence(timeout: 2))`.
- [ ] **Step 2: Bevestig rood** — `AppConstants.privacyURL` en `about.privacy` bestaan nog niet: Run `grep -rn "privacyURL\|about.privacy" apple/Skikaart` · Expected: geen treffers (Swift draait pas op CI).
- [ ] **Step 3: Implementeer**
  - `AppConstants.privacyURL = webBase.appendingPathComponent("privacy")`, `supportURL = webBase.appendingPathComponent("support")`.
  - `AboutSection`: een `Section("Over de Skikaart")` met `Link("Privacybeleid", destination: AppConstants.privacyURL)` (`.accessibilityIdentifier("about.privacy")`), `Link("Hulp & contact", destination: AppConstants.supportURL)` (`about.support`), de bronvermelding uit `WelcomeView` regel 58 als `Text` in `.footnote`, en `Text("Versie \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")`. Systeemstijl van `List`, geen eigen glas.
  - Voeg `AboutSection()` als laatste item toe in `SavedView.body`'s `List`.
- [ ] **Step 4: Schrijf `docs/app-store/privacybeleid.md`** met deze vaste kopjes: *Wie zijn wij* (naam en contact-e-mail: in te vullen door de eigenaar), *Wat blijft op je iPhone* (skidagen/GPS-sporen, favorieten, offline kaarten — nooit verstuurd), *Familiegroep* (alleen als je meedoet: gekozen naam en, als *Locatie delen* aan staat, je actuele locatie, opgeslagen op de server van ski-app.skikaart.workers.dev en alleen zichtbaar voor groepsleden; gewist met *Groep verlaten*), *Diensten van derden* (OpenFreeMap-kaarttegels, Open-Meteo-weer, AWS-hoogtetegels, unpkg/jsDelivr voor de 3D-weergave — zij zien je IP-adres, geen locatie), *Geen tracking of advertenties*, *Je rechten (AVG)*, *Wijzigingen*. Datum: 2026-12-08.
- [ ] **Step 5: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen, linter 0/0.
- [ ] **Step 6: Commit & push** — `git commit -m "feat: privacybeleid en support bereikbaar via Bewaard › Over de Skikaart"` · Expected: `ios.yml` groen, nieuwe unit- en UI-test geslaagd, schermafdruk *Bewaard* toont de sectie.
- [ ] **Step 7: Handwerk eigenaar (blokkerend voor Task 7)** — publiceer `privacybeleid.md` op `/privacy` en een supportpagina (contactadres + korte FAQ) op `/support` vanuit de web-app-repo. Verifieer: `curl -sI https://ski-app.skikaart.workers.dev/privacy` en `/support` geven `200`.

---

### Task 3: Familiegegevens aantoonbaar wissen bij *Groep verlaten*

**Files:**
- Modify: `apple/Skikaart/Services/FamilyModel.swift` (`init`, `leaveGroup()`, `handleError(_:)`)
- Modify: `apple/Skikaart/Views/FamilyView.swift:299-306` (bevestigingsdialoog)
- Test: `apple/SkikaartTests/FamilyLeaveTests.swift`

**Interfaces:**
- Consumes: `FamilyClient(session:baseURL:)`, `FileStore(rootURL:)` (bestaand).
- Produces: `public init(files: FileStore = .shared, client: FamilyClient = FamilyClient())`; `@discardableResult public func leaveGroup() async -> Bool` (true = lokaal opgeruimd).

- [ ] **Step 1: Controleer het servergedrag** (de server zit in de web-app-repo, niet hier):

```bash
B=https://ski-app.skikaart.workers.dev/api/groups
R=$(curl -s -X POST "$B" -H 'content-type: application/json' -d '{"groupName":"Releasetest","memberName":"Test"}')
CODE=$(echo "$R" | python3 -c 'import json,sys;print(json.load(sys.stdin)["code"])')
AUTH=$(echo "$R" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["member"]["id"]+"."+d["token"])')
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$B/$CODE/leave" -H "authorization: Bearer $AUTH"
curl -s -o /dev/null -w '%{http_code}\n' "$B/$CODE/state" -H "authorization: Bearer $AUTH"
```

  Expected: eerst `2xx`, daarna `401` of `404`. Is de tweede `200`, stop deze taak en meld het aan de eigenaar: de server moet het lid wissen (wijziging in de web-app-repo).
- [ ] **Step 2: Write the failing tests** — `@Suite("Groep verlaten") @MainActor struct FamilyLeaveTests` met een `StubURLProtocol` (vaste statuscode per test, of `URLError(.notConnectedToInternet)`), een `FileStore(rootURL:)` in een tijdelijke map waarin `family.json` met geldige `FamilyCredentials` staat, en `await model.loadInitialState()` vooraf:
  - `leaveKeepsCredentialsWhenServerUnreachable`: stub gooit `URLError(.notConnectedToInternet)` → `#expect(await model.leaveGroup() == false)`, `#expect(model.creds != nil)`, `#expect(model.errorMessage == "Verlaten lukte niet. Probeer het opnieuw als je bereik hebt.")`.
  - `leaveClearsLocallyWhenServerSaysGone`: stub 404 → `#expect(await model.leaveGroup() == true)`, `#expect(model.creds == nil)`, `#expect(model.errorMessage == nil)`.
  - `leaveClearsLocallyOnSuccess`: stub 204 → `true`, `creds == nil`, en `family.json` bestaat niet meer.
- [ ] **Step 3: Implementeer** — `client` wordt een init-parameter. `leaveGroup()`: roep de server aan; bij succes of `FamilyError` met status 401/404 → bestaande lokale opruiming, return `true`; bij elke andere fout → polling herstarten, `errorMessage` zetten op bovenstaande tekst, return `false`. `handleError` blijft bij 401/404 `leaveGroup()` aanroepen (dat ruimt nu altijd lokaal op, dus geen lus).
- [ ] **Step 4: Dialoogtekst** — vervang het bericht in `FamilyView` door `Text("Je naam en locatie worden van de server gewist. Je kunt later opnieuw meedoen met de groepscode.")` (alleen als stap 1 `401`/`404` gaf).
- [ ] **Step 5: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen.
- [ ] **Step 6: Commit & push** — `git commit -m "fix: groep verlaten wist pas lokaal als de server het lid verwijderde"` · Expected: `ios.yml` groen inclusief de drie `FamilyLeaveTests`.

---

### Task 4: Schermafbeeldingen in App Store-formaat (6,9 inch)

**Files:**
- Modify: `scripts/simulator-native-screens.sh` (toestelkeuze + afmetingscontrole)
- Create: `.github/workflows/app-store-screenshots.yml`

**Interfaces:**
- Consumes: `scripts/simulator-native-screens.sh <app> <uitvoermap>` (bestaand) en de `-skikaartStart`-routes die het al gebruikt.
- Produces: env-variabele `SIM_DEVICE_NAME` (optioneel; standaard ongewijzigd gedrag) en `EXPECT_SIZE` (optioneel, bv. `1320x2868`); artifact `App-Store-schermafbeeldingen`.

- [ ] **Step 1: Toestelkeuze** — als `SIM_DEVICE_NAME` gezet is, kiest het Python-fragment het beschikbare toestel met exact die naam en stopt het script met een foutmelding als dat er niet is; zonder variabele blijft de huidige keuze.
- [ ] **Step 2: Afmetingscontrole** — als `EXPECT_SIZE` gezet is, controleert `shot()` na elke `screenshot` met `sips -g pixelWidth -g pixelHeight` dat de PNG exact die maat heeft en `hasAlpha: no` meldt (`sips -g hasAlpha`); anders `exit 1` met de bestandsnaam.
- [ ] **Step 3: Workflow** `app-store-screenshots.yml` (`workflow_dispatch`, `macos-latest`): dezelfde voorbereiding als de `swiftui`-job in `ios.yml` (npm ci, build:core, xcodegen, packages, Release-simulatorbuild), dan `SIM_DEVICE_NAME="iPhone 17 Pro Max" EXPECT_SIZE=1320x2868 bash scripts/simulator-native-screens.sh <app> store-shots`, upload `store-shots/*.png` als artifact.
- [ ] **Step 4: Lokale check** — Run: `bash -n scripts/simulator-native-screens.sh` · Expected: geen uitvoer.
- [ ] **Step 5: Commit, push en draai de workflow** — `git commit -m "ci: App Store-schermafbeeldingen op 6,9 inch"`; start via `gh api -X POST repos/dirkiee2/skikaart-ios/actions/workflows/app-store-screenshots.yml/dispatches -f ref=claude/great-gates-71d1x3` · Expected: run groen; de eigenaar kiest 3–10 lichte afbeeldingen (voorstel: start, Ischgl, piste+profiel, route, skidag, familie).

---

### Task 5: Metadata en reviewnotities

**Files:**
- Create: `docs/app-store/metadata.md`

**Interfaces:**
- Consumes: URL's uit Task 2, uitkomst van Task 3 stap 1.
- Produces: kant-en-klare teksten voor Task 7.

- [ ] **Step 1: Schrijf `metadata.md`** met deze velden, elk binnen de limieten uit *Global Constraints*:
  - Naam `Skikaart`; ondertitel (bv. `Pistekaart, route & skidag`); promotietekst; beschrijving (gebaseerd op *Wat de app kan* in `README.md`); trefwoorden; primaire categorie *Navigatie*, secundaire *Sport*; copyright-regel; privacy- en support-URL.
  - **Privacylabels** (moeten overeenkomen met Task 1): *Precieze locatie* en *Naam* — gekoppeld aan de gebruiker, niet voor tracking, doel *App-functionaliteit*; verder niets verzameld.
  - **Leeftijdsclassificatie**: alle inhoudsvragen *Nee/Geen*; *Onbeperkte webtoegang*: Nee; *Door gebruikers gemaakte inhoud / berichten*: Ja (familiegroep, alleen met code) — controleer welke klasse App Store Connect daaruit afleidt.
  - **Reviewnotities** (Engels): waarom *Altijd*-locatie (opname van de skidag met de telefoon in de zak, plus Live Activity); de testgroepcode uit Task 7 stap 1; dat *Skidag › Start* ook buiten een skigebied opneemt (lopen volstaat); dat *Skidag › Importeren* een `.gpx`- of `.slopes`-bestand accepteert; dat de AI-functie *Vraag de berg* lokaal draait via Apple Foundation Models.
- [ ] **Step 2: Controleer lengtes** — Run per veld: `printf '%s' '<tekst>' | wc -m` · Expected: naam/ondertitel ≤ 30, promotietekst ≤ 170, trefwoorden ≤ 100, beschrijving ≤ 4000.
- [ ] **Step 3: Commit** — `git commit -m "docs: App Store-metadata en reviewnotities"`.

---

### Task 6: Versie 2.6.0 naar TestFlight

**Files:**
- Modify: `apple/project.yml` (`MARKETING_VERSION: "2.6.0"`)

- [ ] **Step 1: Verhoog de versie** naar `2.6.0`.
- [ ] **Step 2: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen.
- [ ] **Step 3: Commit & push** — `git commit -m "chore: versie 2.6.0 voor de App Store"` · Expected: `ios.yml` groen.
- [ ] **Step 4: Eigenaar merget naar `main`** (na review) en start *Actions › Native SwiftUI naar TestFlight* op `main` · Expected: run groen, build 2.6.0 verschijnt in TestFlight zonder waarschuwingen over het privacymanifest (ITMS-91053/91061) in de e-mail van Apple.
- [ ] **Step 5: Rooktest op een echte iPhone** via TestFlight: skidag opnemen met scherm uit (≥ 10 min), Live Activity zichtbaar, familiegroep aanmaken en verlaten, privacylink opent. Expected: alles werkt; anders eerst repareren.

---

### Task 7: Insturen in App Store Connect (handwerk eigenaar)

- [ ] **Step 1:** Maak in de app een testgroep *App Review* aan en noteer de code voor de reviewnotities.
- [ ] **Step 2:** *Business*: kies je status voor de EU-regels (DSA): **handelaar** (dan worden adres, telefoon en e-mail openbaar in de App Store) of **geen handelaar**. Zonder deze keuze is de app niet beschikbaar in EU-landen.
- [ ] **Step 3:** *App-informatie*: naam, ondertitel, categorieën, privacybeleid-URL, leeftijdsclassificatie (uit `metadata.md`).
- [ ] **Step 4:** *App-privacy*: vul de labels in exact zoals in `metadata.md`.
- [ ] **Step 5:** *Prijs en beschikbaarheid*: gratis; kies landen (minimaal Nederland en België).
- [ ] **Step 6:** Nieuwe versie **2.6.0**: schermafbeeldingen (Task 4), promotietekst, beschrijving, trefwoorden, support-URL, build 2.6.0 selecteren, reviewnotities + contactgegevens, uitgave *Handmatig*.
- [ ] **Step 7:** *Verstuur voor beoordeling*. Expected: status *Wacht op beoordeling*; na goedkeuring (meestal 1–2 dagen) op *Geef deze versie uit* tikken.
- [ ] **Step 8 (bij afwijzing):** lees de genoemde richtlijn in *Resolution Center*, los op in een nieuwe taak, verhoog naar 2.6.1 en herhaal Task 6–7.

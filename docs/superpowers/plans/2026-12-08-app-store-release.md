# App Store-release Skikaart — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** De Skikaart (v2.5.0, al werkend via TestFlight) klaarmaken voor en insturen naar de App Store-review.

**Architecture:** `native-testflight.yml` heeft al builds naar TestFlight geüpload. Dit plan voegt privacyverklaringen, controleerbare verwijdering van familiegegevens, schermafbeeldingen en metadata toe. De releasekandidaat wordt na ondertekening gecontroleerd. De eigenaar dient de build daarna handmatig in via App Store Connect.

**Tech Stack:** SwiftUI (iOS 26), XcodeGen (`apple/project.yml`), Swift Testing, XCUITest, GitHub Actions (macOS-runner), App Store Connect.

**Spec:** Er is geen apart spec-document; dit plan volgt de release-checklist uit het gesprek van 2026-12-08 (samengevat onder *Global Constraints*).

## Global Constraints

- iOS 26.0+, Swift 6 met `SWIFT_STRICT_CONCURRENCY: complete`, native Liquid Glass (`docs/liquid-glass/SKILL.md`); `npm run lint:glass` moet 0 errors en 0 warnings geven.
- Bewerk `shared/` nooit rechtstreeks. `apple/Skikaart.xcodeproj` en `apple/Skikaart/Resources/SkiCore.js` worden gegenereerd en blijven buiten Git.
- Draai lokaal `npm run build:core`, `npm run typecheck`, `npm test` en `npm run lint:glass`. Gebruik de macOS-job van `ios.yml` voor de Swift-tests en XCUITests.
- Werkbranch: `claude/great-gates-71d1x3`. Geen PR zonder expliciete vraag van de gebruiker.
- Alle gebruikerstekst in het Nederlands, in de toon van de bestaande app (je/jij, kort).
- Bundle-ID's blijven `nl.skikaart.app` en `nl.skikaart.app.widgets`; App Group `group.nl.skikaart.app`.
- Privacybeleid-URL: `https://ski-app.skikaart.workers.dev/privacy`; support-URL: `https://ski-app.skikaart.workers.dev/support` (beide gepubliceerd vanuit de web-app-repo, zie Task 2).
- Nieuwe versie: `MARKETING_VERSION: "2.6.0"` (eerste publieke App Store-versie).
- App Store-schermafbeeldingen: iPhone 6,9 inch, 1320×2868 px (portret), PNG, zonder alfakanaal. Controleer de [actuele schermformaten](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) en [SDK-eisen](https://developer.apple.com/support/upcoming-requirements/) op de dag van indienen. Voor een indiening vanaf april 2027 kondigt Apple een iOS 27 SDK en extra iPhone Duo-schermafbeeldingen aan. [App Store Connect-release notes](https://developer.apple.com/help/app-store-connect/release-notes/)
- Tekstlimieten App Store Connect: naam ≤ 30 tekens, ondertitel ≤ 30, promotietekst ≤ 170, beschrijving ≤ 4000. Trefwoorden zijn kommagescheiden, samen maximaal 100 UTF-8-bytes. [Versiemetadata](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)

## Review Focus

1. **Groep verlaten zonder bereik.** De app toont een fout en bewaart de gegevens die nodig zijn om opnieuw te proberen. → Task 3, stap 2.
2. **Lid verliest toegang, maar groepsdata blijven staan.** Controleer opslag én zichtbaarheid via een tweede lid. Een algemene `401/404` zegt alleen iets over de toegang of de opgevraagde route. → Task 3, stap 1.
3. **De app is ondertekend, maar de widget kan niet bij de skidag.** Controleer beide handtekeningen en test de beginschermwidget op een iPhone. → Task 6, stappen 4–6.
4. **De privacylink opent de startpagina.** De server geeft daarvoor ook HTTP 200. Controleer de inhoud van beide pagina’s en de bereikbaarheid van de links in de app. → Task 2, stappen 1 en 7.
5. **Schermafbeelding heeft de verkeerde maat of een alfakanaal.** Valideer de uiteindelijke bestanden vóór het uploaden. → Task 4, stappen 2 en 5.

## Volgorde

Start Task 0, de backendcontrole in Task 3, de schermafbeeldingen in Task 4 en de DSA-verklaring uit Task 7 vroeg. Task 1 en de definitieve privacyteksten en labels in Tasks 2 en 5 volgen uit de inventaris in Task 0 en het wisgedrag in Task 3. Task 6 gebruikt de afgeronde app-wijzigingen. Dien pas in via Task 7 wanneer de pagina’s live staan, de releasekandidaat op een iPhone is getest en de resultaten uit Tasks 0–6 zijn vastgelegd.

### Task 0 — Gegevens en bewaartermijnen vaststellen

- [ ] **Inventariseer de gegevensstromen.** Volg `FamilyClient.swift`, `FamilyModel.swift` en de routes in de web-app. Noteer per veld wat wordt verzonden, wie toegang heeft, wat wordt opgeslagen en hoelang. Dek minimaal naam, groepsnaam, lid-ID, sessiegegevens, livepositie, ontmoetingspunt, planningsitems, gedeelde tekst en locaties, meldingen en eventuele logs af. Controleer de huidige claims in `FamilyView.swift` over 12 uur voor posities en 30 dagen voor inactieve groepen bij de bron.
- [ ] **Controleer derden en verwerking op het toestel.** Leg per dienst vast welke gegevens zij ontvangen en bewaren. Begin bij kaart- en hoogtetegels, Open-Meteo, de webweergave en CDN’s, en controleer de ingebouwde SDK’s zoals MapLibre. Onderscheid kaart- of skigebiedcoördinaten van de gemeten gebruikerspositie. Neem expliciete deelacties mee bij uitspraken over lokaal bewaarde skidagen en GPS-sporen. Voor Apples privacylabels telt ook wat partners langer bewaren dan nodig is om het verzoek in realtime af te handelen. [Apple over privacylabels](https://developer.apple.com/app-store/app-privacy-details/)
- [ ] **Maak `docs/app-store/gegevensinventaris.md`.** Leg per gegevensstroom bron, ontvanger, doel, bewaartermijn, verwijderpad en de bijbehorende Apple-categorie vast. Gebruik dit overzicht voor manifest, privacybeleid en App Store Connect. Te toetsen categorieën zijn *Naam*, *Precieze locatie*, *Overige gebruikersinhoud* en *Gebruikers-ID*. Leg afwijkingen tussen de broncode, de backend en de bestaande teksten vast en los ze op vóór Tasks 1, 2 en 5 hun definitieve inhoud krijgen.

---

### Task 1 — Privacymanifesten voor app en widget

**Files:**
- Create: `apple/Skikaart/PrivacyInfo.xcprivacy`
- Create: `apple/SkikaartWidgetExtension/PrivacyInfo.xcprivacy`
- Modify: `apple/project.yml` (beide targets: `excludes` + expliciete resource, zelfde patroon als `Resources/SkiCore.js`)
- Modify: `.github/workflows/ios.yml` (na stap *SwiftUI-app bouwen voor simulator*)
- Test: `apple/SkikaartTests/PrivacyManifestTests.swift`

**Interfaces:**
- Consumes: `docs/app-store/gegevensinventaris.md` uit Task 0.
- Produces: `PrivacyInfo.xcprivacy` in `Skikaart.app/` en in `Skikaart.app/PlugIns/SkikaartWidgetExtension.appex/`.

Gebruik voor de app `NSPrivacyAccessedAPICategoryUserDefaults` met redenen `CA92.1` en `1C8F.1`, en voor de widget `1C8F.1`. Bouw `NSPrivacyCollectedDataTypes`, doelen en gekoppeldheid op uit de bevestigde gegevensinventaris. Voor de huidige familiefunctie is het verwachte doel *App-functionaliteit*. Gebruik `NSPrivacyTracking = false` en lege trackingdomeinen als de inventaris dat bevestigt. De widget verwacht een lege lijst voor verzamelde gegevens zolang hij alleen de lokale App Group leest. [Apple over privacymanifesten](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files)

- [ ] **Step 1 — Schrijf `PrivacyManifestTests.appManifest()`.** Laad `PrivacyInfo.xcprivacy` via `Bundle.main` in de gehoste Swift-test. Parse de plist met `PropertyListSerialization`. Assert de exacte verzameling UserDefaults-redenen, de trackinginstelling en de in Task 0 vastgelegde verzameling typen, doelen en gekoppeldheid. Bevestig op macOS dat de test faalt wanneer het manifest ontbreekt.

- [ ] **Step 2 — Controleer de SDK’s.** Controleer in de opgeloste SDK-versies of verplichte manifesten en required-reason API’s gedekt zijn. Bevestig het resultaat voor de uiteindelijke bundels met het Xcode-privacyrapport in Task 6.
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

### Task 2 — Privacybeleid en support bereikbaar in de app

**Files:**
- Modify: `apple/Skikaart/Theme/AppTheme.swift` (`AppConstants`)
- Create: `apple/Skikaart/Views/AboutSection.swift`
- Modify: `apple/Skikaart/Views/SavedView.swift` (laatste `Section` in de `List`, na *Populaire skigebieden*)
- Create: `docs/app-store/privacybeleid.md`
- Test: `apple/SkikaartTests/NewFeaturesTests.swift`, `apple/SkikaartUITests/SkikaartUITests.swift`

**Interfaces:**
- Consumes: de gegevensinventaris uit Task 0 en het bevestigde wisgedrag uit Task 3.
- Produces: `AppConstants.privacyURL: URL`, `AppConstants.supportURL: URL`; `struct AboutSection: View` (geen parameters).

- [ ] **Step 1 — Schrijf de tests voor beide links.**
  - Unit (in `NewFeaturesTests`): `@Test("Privacy- en support-URL wijzen naar de web-app")` → `#expect(AppConstants.privacyURL.absoluteString == "https://ski-app.skikaart.workers.dev/privacy")` en `#expect(AppConstants.supportURL.absoluteString == "https://ski-app.skikaart.workers.dev/support")`.
  - UI: voeg `testSavedTabShowsPrivacyAndSupportLinks()` toe. Open `Bewaard` via de bestaande tab-helper, scroll waar nodig en controleer of `about.privacy` en `about.support` bereikbaar zijn. Gebruik `ios.yml` voor licht en `native-ui-tests.yml` voor donker. Controleer tevens op een iPhone met grote systeemtekst of beide links leesbaar en tikbaar blijven.
- [ ] **Step 2 — Bevestig dat de tests de ontbrekende links vinden.** Draai op macOS of in CI de UI-test terwijl de sectie nog ontbreekt. Voeg vervolgens de URL-test toe en bevestig dat de nieuwe URL-constanten ontbreken voordat je ze implementeert.
- [ ] **Step 3: Implementeer**
  - `AppConstants.privacyURL = webBase.appendingPathComponent("privacy")`, `supportURL = webBase.appendingPathComponent("support")`.
  - `AboutSection`: een `Section("Over de Skikaart")` met `Link("Privacybeleid", destination: AppConstants.privacyURL)` (`.accessibilityIdentifier("about.privacy")`), `Link("Hulp & contact", destination: AppConstants.supportURL)` (`about.support`), de bronvermelding uit `WelcomeView` regel 58 als `Text` in `.footnote`, en `Text("Versie \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")`. Systeemstijl van `List`, geen eigen glas.
  - Voeg `AboutSection()` als laatste item toe in `SavedView.body`'s `List`.
- [ ] **Step 4 — Schrijf `docs/app-store/privacybeleid.md`.** Gebruik de kopjes *Wie zijn wij*, *Wat blijft op je iPhone*, *Familiegroep*, *Diensten van derden*, *Je rechten* en *Wijzigingen*. Vul de echte naam en contactgegevens van de verantwoordelijke in, vermeld de ingangsdatum en beschrijf per gegevensstroom de doeleinden, ontvangers en bewaartermijnen uit Task 0. Leg uit hoe je locatiedeling intrekt, wat *Groep verlaten* verwijdert, wat eventueel nog wordt bewaard en hoe je om verwijdering vraagt. Gebruik de uitkomst van Task 3 voor de belofte in de app en in het beleid. [App Review-richtlijn 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy)
- [ ] **Step 5: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen, linter 0/0.
- [ ] **Step 6: Commit & push** — `git commit -m "feat: privacybeleid en support bereikbaar via Bewaard › Over de Skikaart"` · Expected: `ios.yml` groen, nieuwe unit- en UI-test geslaagd, schermafdruk *Bewaard* toont de sectie.
- [ ] **Step 7 — Publiceer en controleer beide pagina’s.** Publiceer vanuit de web-app-repo `/privacy` met het beleid en `/support` met contactgegevens en een korte FAQ. Open beide URL’s zonder login, volg eventuele redirects en controleer op een echte iPhone dat elke link vanuit de app de bedoelde titel en volledige inhoud toont. Gebruik bij een geautomatiseerde controle ook een inhoudsassertie. De huidige startpagina, `/privacy` en `/support` gaven alle drie HTTP 200 met dezelfde HTML. Deze stap moet klaar zijn vóór Task 7.

---

### Task 3 — Familiegegevens aantoonbaar wissen bij *Groep verlaten*

**Files:**
- Modify: `apple/Skikaart/Services/FamilyModel.swift` (`init`, `leaveGroup()`, `handleError(_:)`, locatiedeling en opgeslagen voorkeur)
- Modify: `apple/Skikaart/Views/FamilyView.swift` (bevestigingsdialoog en locatiedeling)
- Modify if needed: `apple/Skikaart/Services/FamilyClient.swift` en de leave-route met bijbehorende tests in de web-app-repo.
- Test: `apple/SkikaartTests/FamilyLeaveTests.swift`

**Interfaces:**
- Consumes: `FamilyClient(session:baseURL:)`, `FileStore(rootURL:)` en het in stap 1 geteste servercontract voor `POST /api/groups/{code}/leave`.
- Produces: `public init(files: FileStore = .shared, client: FamilyClient = FamilyClient())` en `@discardableResult public func leaveGroup() async -> Bool`. `true` betekent dat de server het wissen heeft bevestigd en de app het lokale lidmaatschap heeft opgeruimd.

- [ ] **Step 1 — Verifieer het backendcontract met twee testleden.** Maak in een testomgeving een groep aan met fictieve leden A en B. Vul voor A een positie, ontmoetingspunt, planningsitem en gedeelde tekst in. Laat A vertrekken en controleer drie zaken:
  1. De server bevestigt de verwijdering. De oude token van A kan daarna geen groepsgegevens meer lezen of schrijven.
  2. B houdt toegang tot de groep en ziet A, diens locatie en diens gewiste bijdragen nergens meer terug. Controleer ook een groepsnaam die A’s naam bevat en meldingen die A’s informatie bevatten. Herhaal voor een groep waarvan het laatste lid vertrekt.
  3. Bevestig met backendtests en inspectie van testopslag wat wordt gewist en welke eventuele wettelijk vereiste kopieën nog worden bewaard. Test het verlies van de eerste succesvolle respons en een herhaalde leave-aanvraag. De server geeft dan een contractueel herkenbare bevestiging dat het lid al is gewist. Een algemene `401/404` kan ook door een ongeldige token of een ontbrekende route ontstaan. Leg vast wat de route garandeert en herstel eventuele afwijkingen in de web-app-repo vóór de release. [Apple over het wissen van gastaccounts en gedeelde bijdragen](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)
- [ ] **Step 2 — Schrijf `FamilyLeaveTests`.** Gebruik een `StubURLProtocol` per route en een tijdelijke `FileStore(rootURL:)` met `family.json` en `family-state.json`. Geef `/state` zijn eigen respons omdat `loadInitialState()` polling start. Test de volgende gevallen op macOS of in CI vóór de fix:
  - `leaveKeepsCredentialsWhenServerUnreachable` controleert dat `URLError(.notConnectedToInternet)` `false` oplevert, de sessie en bestanden behoudt en de gebruiker vraagt het opnieuw te proberen. Controleer ook een algemene `401/404`, een serverfout en een geannuleerde refresh.
  - `leaveClearsLocallyOnSuccess` en `leaveClearsLocallyWhenServerConfirmsPriorDeletion` controleren `true`, verwijdering van beide lokale bestanden en lege groepsstatus en kaartoverlay, ook na herladen. Gebruik voor de tweede test het bevestigde antwoord uit stap 1.
  - `leaveIgnoresLateRefreshAndDuplicateTap` controleert dat late HTTP-antwoorden de cache niet herstellen en een dubbele tik één verwijderverzoek oplevert.
  - `newMembershipSharesOnlyAfterOptIn` controleert dat een nieuw lidmaatschap geen liveposities verstuurt vóór de gebruiker *Locatie delen* aanzet. Test ook herstart na een bewuste keuze, uitzetten en opnieuw lid worden.
- [ ] **Step 3 — Implementeer het leave-gedrag.** Injecteer `FamilyClient`. Pauzeer polling en het versturen van nieuwe posities tijdens het verzoek. Ruim lokale lidmaatschapsgegevens pas op na de bevestiging uit stap 1. Bewaar bij een onbesliste uitkomst de gegevens voor een nieuwe poging, hervat polling als het scherm actief is en laat de foutmelding zichtbaar tot de gebruiker opnieuw probeert of de melding sluit. Laat `handleError(_:)` bij een algemene `401/404` de ontoegankelijke groep afhandelen zonder automatisch opnieuw te wissen of een wisbevestiging te tonen. Negeer resultaten van een refresh voor een inmiddels vertrokken lid.
- [ ] **Step 4 — Maak de werking zichtbaar in `FamilyView`.** Toon wat het wissen volgens stap 1 doet en geef een concrete foutmelding als de bevestiging uitblijft. Houd de actie om opnieuw te proberen bereikbaar, ook als groepsdetails niet geladen kunnen worden. Start automatisch delen uitgeschakeld bij het aanmaken van of deelnemen aan een groep. Bewaar de expliciete keuze per lidmaatschap. Behoud bij een update alleen een bestaande keuze die aantoonbaar bij het huidige lidmaatschap hoort. Laat de app zonder deling gewoon een skidag opnemen.
- [ ] **Step 5: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen.
- [ ] **Step 6 — Commit en verifieer CI.** `git commit -m "fix: bevestig wissen van het familielidmaatschap"` · Expected: `ios.yml` is groen, inclusief `FamilyLeaveTests`. Leg de uitslag van de test met twee leden en van de backendtests vast bij de gegevensinventaris. Laat testtokens en groepscodes uit Git en de logs.

---

### Task 4 — Schermafbeeldingen in App Store-formaat (6,9 inch)

**Files:**
- Modify: `scripts/simulator-native-screens.sh` (toestelkeuze + afmetingscontrole)
- Create: `.github/workflows/app-store-screenshots.yml`

**Interfaces:**
- Consumes: `scripts/simulator-native-screens.sh <app> <uitvoermap>` (bestaand) en de `-skikaartStart`-routes die het al gebruikt.
- Produces: env-variabele `SIM_DEVICE_NAME` (optioneel; standaard ongewijzigd gedrag) en `EXPECT_SIZE` (optioneel, bv. `1320x2868`); artifact `App-Store-schermafbeeldingen`.

- [ ] **Step 1: Toestelkeuze** — als `SIM_DEVICE_NAME` gezet is, kiest het Python-fragment het beschikbare toestel met exact die naam en stopt het script met een foutmelding als dat er niet is; zonder variabele blijft de huidige keuze.
- [ ] **Step 2 — Normaliseer en controleer de PNG’s.** Controleer in `shot()` bij `EXPECT_SIZE` de afmetingen met `sips`. Zet een PNG met alfakanaal om naar RGB-PNG op een effen achtergrond, bijvoorbeeld met `magick` en `PNG24:` naar een tijdelijk bestand. Controleer het eindbestand opnieuw op de gevraagde maat en `sips -g hasAlpha` → `no`. Toon de bestandsnaam en stop wanneer de conversie of validatie faalt.
- [ ] **Step 3 — Voeg `app-store-screenshots.yml` toe.** Gebruik `macos-latest` en dezelfde voorbereiding als `ios.yml`. Controleer dat de simulator en de gebruikte PNG-converter beschikbaar zijn. Draai `SIM_DEVICE_NAME="iPhone 17 Pro Max" EXPECT_SIZE=1320x2868 bash scripts/simulator-native-screens.sh <app> store-shots` en upload `store-shots/*.png` als artifact. Geef de workflow `workflow_dispatch` voor gebruik na de merge en een `push`-trigger voor de releasebranch, beperkt tot wijzigingen aan de workflow of het screenshot-script. Zo kan de branch de eerste verificatie zelf draaien. Handmatig starten vereist dat het workflowbestand op de default branch staat. [GitHub Actions-events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_dispatch)
- [ ] **Step 4: Lokale check** — Run: `bash -n scripts/simulator-native-screens.sh` · Expected: geen uitvoer.
- [ ] **Step 5 — Verifieer het artifact.** Commit de wijziging en controleer na de push de run van de releasebranch. De eigenaar kiest 3–10 lichte afbeeldingen, bijvoorbeeld start, Ischgl, pisteprofiel, route, skidag en familie. Gebruik fictieve gegevens. Controleer de beelden op lege kaarten, placeholders en persoonlijke gegevens. Maak de definitieve set op de versie die wordt ingestuurd.

---

### Task 5 — Metadata en reviewnotities

**Files:**
- Create: `docs/app-store/metadata.md`

**Interfaces:**
- Consumes: de bevestigde gegevensinventaris uit Task 0, de URL’s uit Task 2 en het bevestigde wisgedrag uit Task 3.
- Produces: kant-en-klare teksten voor Task 7.

- [ ] **Step 1: Schrijf `metadata.md`** met deze velden, elk binnen de limieten uit *Global Constraints*:
  - Naam `Skikaart`; ondertitel (bv. `Pistekaart, route & skidag`); promotietekst; beschrijving (gebaseerd op *Wat de app kan* in `README.md`); trefwoorden; primaire categorie *Navigatie*, secundaire *Sport*; copyright-regel; privacy- en support-URL.
  - **Privacylabels.** Noteer per bevestigde categorie het doel, of gegevens gekoppeld zijn aan de gebruiker en of ze voor tracking worden gebruikt. Vergelijk met de inventaris, het Xcode-privacyrapport en het beleid. Voeg bevestigde gegevensstromen van derden toe bij de App Store-antwoorden.
  - **Leeftijdsclassificatie.** Vul de vragen in op basis van de werkende build. Benoem de vrije tekst in besloten familiegroepen en beoordeel de vragen over gebruikersinhoud, berichten en webtoegang afzonderlijk. Leg vast of richtlijn 1.2 op de familiefunctie van toepassing is en hoe de app in dat geval voldoet. [App Review-richtlijn 1.2](https://developer.apple.com/app-store/review/guidelines/#user-generated-content)
  - **Reviewnotities in het Engels.** Leg uit waarvoor *Altijd*-locatie nodig is en hoe een reviewer *Skidag › Start* buiten een skigebied kan testen. Geef stappen om met de testgroep uit Task 7 lid te worden, locatie aan en uit te zetten en het lidmaatschap te wissen. Beschrijf `.gpx`- en `.slopes`-import, de Live Activity en de toestelvereisten voor *Vraag de berg*, dat lokaal draait via Apple Foundation Models. Zet de werkende testgroepcode in App Store Connect.
  - **Content Rights.** Leg de gebruiksrechten, licentievoorwaarden en vereiste bronvermeldingen vast voor onder andere OpenStreetMap, OpenSkiMap, OpenFreeMap en de hoogtedata. Controleer de voorwaarden ook voor de screenshots. [App-informatie in App Store Connect](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)
- [ ] **Step 2 — Controleer de lengtes.** Gebruik `wc -m` in een UTF-8-locale voor de tekenlimieten en `printf '%s' '<trefwoorden>' | wc -c` voor de limiet van 100 bytes.
- [ ] **Step 3: Commit** — `git commit -m "docs: App Store-metadata en reviewnotities"`.

---

### Task 6 — Versie 2.6.0 naar TestFlight

**Files:**
- Modify: `apple/project.yml` (`MARKETING_VERSION: "2.6.0"`)
- Modify if needed: `.github/workflows/native-testflight.yml` (inspecteerbare distributie-export en upload)

- [ ] **Step 1: Verhoog de versie** naar `2.6.0`.
- [ ] **Step 2: Lokale checks** — `npm run build:core && npm run typecheck && npm test && npm run lint:glass` · Expected: groen.
- [ ] **Step 3: Commit & push** — `git commit -m "chore: versie 2.6.0 voor de App Store"` · Expected: `ios.yml` groen.
- [ ] **Step 4 — Bereid de controle van de ondertekende distributiebuild voor.** Gebruik op de macOS-runner de ondertekende `.ipa` die voor upload is bestemd. Als `destination=upload` geen inspecteerbare `.ipa` vóór upload oplevert, exporteer naar `destination=export` met dezelfde App Store-distributieconfiguratie en upload daarna datzelfde bestand met een ondersteunde Apple-tool. Pak de `.ipa` uit en voer `codesign -d --entitlements -` uit op `Payload/Skikaart.app` én op `PlugIns/SkikaartWidgetExtension.appex` daarin. Controleer in beide de sleutel `com.apple.security.application-groups` met `group.nl.skikaart.app`. Controleer de privacymanifesten in beide bundels en vergelijk het Xcode-privacyrapport met Task 0. Leg de versie, `CFBundleVersion` en resultaten vast bij de run. [Apple over entitlements](https://developer.apple.com/library/archive/technotes/tn2415/_index.html) · [Apple over uploads](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
- [ ] **Step 5 — Upload de gecontroleerde build.** De eigenaar merget na review naar `main` en start *Actions › Native SwiftUI naar TestFlight*. Laat stap 4 in die run uitvoeren vóór upload. Controleer na verwerking dat versie 2.6.0 en het juiste buildnummer in TestFlight staan. Controleer Apple-meldingen over verwerking, inclusief ITMS-91053/91061. Los eventuele privacywaarschuwingen op vóór indiening.
- [ ] **Step 6 — Rooktest op een echte iPhone via TestFlight.** Noteer het buildnummer. Installeer de beginschermwidget, start een skidag, vergrendel de iPhone minstens tien minuten en bevestig dat de opname doorloopt, de Live Activity verschijnt en de beginschermwidget de lopende skidag toont na een widget-update. Test daarnaast de familieflow met twee leden en fictieve gegevens, inclusief opt-in, offline vertrek met foutmelding, opnieuw proberen en het resultaat voor het andere lid. Open ook het privacybeleid en de supportpagina vanuit de app.

---

### Task 7 — Insturen in App Store Connect (handwerk eigenaar)

- [ ] **Step 1 — Maak een aparte testgroep *App Review*.** Gebruik fictieve testgegevens en controleer vanaf een tweede installatie of de code werkt zonder toegang tot gegevens van echte gebruikers. Houd de groep tijdens de beoordeling beschikbaar volgens de geverifieerde vervaltermijn.
- [ ] **Step 2 — Rond de DSA-verklaring af in *Business*.** Geef je status op voor de EU. Als je handelaar bent, rond dan ook de verificatie van de openbare contactgegevens af vóór de release. [Apple over DSA](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
- [ ] **Step 3 — Vul *App-informatie* in.** Gebruik naam, ondertitel, categorieën, privacybeleid-URL en leeftijdsclassificatie uit `metadata.md`. Beantwoord *Content Rights* voor de kaart- en andere externe inhoud met de bevestigde rechten uit Task 5.
- [ ] **Step 4:** *App-privacy*: vul de labels in exact zoals in `metadata.md`.
- [ ] **Step 5:** *Prijs en beschikbaarheid*: gratis; kies landen (minimaal Nederland en België).
- [ ] **Step 6:** Nieuwe versie **2.6.0**: schermafbeeldingen (Task 4), promotietekst, beschrijving, trefwoorden, support-URL, build 2.6.0 selecteren, reviewnotities + contactgegevens, uitgave *Handmatig*.
- [ ] **Step 7 — Verstuur voor beoordeling.** Controleer vlak vóór verzending het buildnummer uit Task 6, de twee openbare pagina’s, de demo-instructies en de actuele vereisten. Volg de reviewstatus in App Store Connect en geef de goedgekeurde versie handmatig uit.
- [ ] **Step 8 — Volg een afwijzing op.** Lees Apples bericht in App Store Connect. Corrigeer een metadata-afwijzing en dien dezelfde build opnieuw in. Vereist de oplossing een wijziging in de app, upload dan een nieuwe build van 2.6.0 met een hoger buildnummer, herhaal de controles van Task 6 en selecteer die build voor de nieuwe indiening. [App- en indieningsstatussen](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-submission-statuses/) · [Een build kiezen](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit/)

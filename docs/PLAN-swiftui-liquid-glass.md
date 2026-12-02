# Plan: de Skikaart ombouwen naar SwiftUI met Liquid Glass

> **Voor wie:** een agent (of ontwikkelaar) die deze repo voor het eerst ziet en de Liquid Glass-skill
> niet geïnstalleerd heeft. Alles wat je nodig hebt staat in dit bestand en in de map
> [`docs/liquid-glass/`](liquid-glass/) (een kopie van de skill, MIT-licentie, zie `docs/liquid-glass/LICENSE`).
>
> **Status:** gestart met Fase 0 & 1 op basis van `main` (na PR #1 t/m #5, incl. TestFlight/EAS).
> Gekozen antwoorden op §11: minimale iOS-versie **26.0**, **donkere modus meteen meenemen** (licht én donker vanaf Fase 0),
> **geen export/import-knop** nodig in de oude React Native-app, en de React Native-app blijft intakt tot expliciet akkoord in Fase 11.
>
> **Taal:** de app, de commits en de README zijn Nederlands. Code-identifiers en API-namen zijn Engels.

---

## Inhoud

1. [Besluit in het kort](#1-besluit-in-het-kort)
2. [De huidige app](#2-de-huidige-app)
3. [Beperkingen waar je rekening mee moet houden](#3-beperkingen-waar-je-rekening-mee-moet-houden)
4. [Doelarchitectuur](#4-doelarchitectuur)
5. [Liquid Glass: wat je moet weten](#5-liquid-glass-wat-je-moet-weten)
6. [Ontwerp per scherm](#6-ontwerp-per-scherm)
7. [Technische onderdelen](#7-technische-onderdelen)
8. [Fasering met acceptatiecriteria](#8-fasering-met-acceptatiecriteria)
9. [Build en CI](#9-build-en-ci)
10. [Controle en "klaar"](#10-controle-en-klaar)
11. [Risico's en open vragen](#11-risicos-en-open-vragen)
12. [Werkafspraken](#12-werkafspraken)

---

## 1. Besluit in het kort

**De app wordt een echte SwiftUI-app** (Swift, SwiftUI, MapLibre Native iOS) in een nieuwe map `apple/`.
De huidige Expo/React Native-app blijft werken en bouwen totdat de SwiftUI-app alles kan wat hij nu kan.
Pas dan, en alleen na akkoord van de eigenaar, gaat de React Native-code weg.

De eigenaar wil een app die aanvoelt als een echte Apple-app. Met SwiftUI krijg je de systeemonderdelen zelf:
- een echt systeempaneel (`.sheet` met detents) dat over de kaart zweeft, zoals in Apple Kaarten;
- de glazen systeembalken, knoppen en het zoekveld;
- glas dat vervormt en samensmelt (`GlassEffectContainer`);
- Dynamic Type, VoiceOver en de toegankelijkheidsinstellingen voor glas.

Expo-bruggen (`expo-glass-effect`, `@expo/ui`) leggen alleen een laagje glas over React Native-views.
Het paneel, het slepen en de lijsten blijven dan nagebouwd.

**De rekencode blijft gedeeld met de web-app.** De map `shared/` (routeplanner, pistegroepen, zoeken,
hoogteprofielen, kaartstijl) komt uit de web-app (repo `Ski-app`) en wordt met `scripts/sync-shared.mjs`
gesynchroniseerd. Die code porten we **niet** naar Swift. We bundelen hem met esbuild tot één JavaScript-bestand
en draaien dat in **JavaScriptCore** (`import JavaScriptCore`, onderdeel van iOS) achter een Swift-laag
`SkiCore`. Zo blijft een verbetering in de web-app met één sync ook in de iPhone-app terechtkomen.
Swift doet alle I/O: netwerk, bestanden, locatie en kaart. JavaScript rekent alleen.

**Afgewezen alternatieven:**

| Alternatief | Waarom niet |
|---|---|
| Expo houden en `expo-glass-effect` op de zwevende knoppen zetten | Kleine winst. Het paneel, de zoekfunctie en de lijsten blijven nagebouwd en voelen niet als iOS. |
| Expo houden, alle UI via `@expo/ui` (SwiftUI in JSX) | Halfslachtig. React Native-views kunnen niet in een SwiftUI-sheet, dus je bouwt toch alles opnieuw, maar dan met een extra laag en de gaten van een jonge bibliotheek. |
| `shared/` volledig porten naar Swift | Ongeveer 3.200 regels die daarna los van de web-app verder leven. Elke fix moet twee keer. Alleen doen als JavaScriptCore echt tekortschiet (zie §11). |

---

## 2. De huidige app

### Wat de app kan (uit `README.md`)

- Winterkaart met reliëf, pistes (in hun kleur) en liften van ongeveer 4.000 skigebieden. Buurgebieden binnen 15 km staan mee op de kaart.
- Zoeken naar skigebieden, en binnen een gebied naar pistes (nummer of naam), liften en plekken (hutten, restaurants, uitzichtpunten). Een kleurfilter licht pistes van één kleur op.
- Per piste: lengte, hoogteverschil, steilste stuk, een hoogteprofiel om overheen te schuiven, en 3D met een vlucht over de piste (via de web-app in een webview, alleen met internet).
- Routeplanner over pistes en liften, met een voorkeur (snelste, tot rood, liever blauw, alleen blauw). De laatste keuze blijft bewaard.
- **Bewaar voor offline**: kaart, reliëf, pistes, plekken en hoogtes van een heel gebied.
- **Mijn skidag**: opnemen met gps, ook met de telefoon in je zak (locatie op "Altijd"). Afdalingen, kilometers, hoogtemeters, topsnelheid en gereden pistes, per dag bewaard.
- **Familiegroep** (dezelfde groep als in de web-app): elkaar op de kaart, ontmoetingspunt, dagplanning. Tijdens het opnemen gaat je plek ook op de achtergrond naar de familie, en krijg je een lokale melding bij nieuws in de groep.
- "Waar ben ik?", ontmoetingspunt en plekken delen via WhatsApp of Berichten.
- Deep links: `skikaart://gebied/<id>`, `…/piste/<groep>`, `…/lift/<id>`, `…/route/<van>-<naar>`, `…/vlucht/<groep>`, `…/bewaar`, `skikaart://skidag[/start]`, `skikaart://familie/<CODE>`. Voor de automatische tests kan de app ook starten met het argument `-skikaartStart "gebied/…"`.

### Waar het in de code zit

| Onderdeel | Bestanden |
|---|---|
| Hoofdscherm: kaart, knoppenkolom, paneel, deep links | `App.tsx` |
| Appstatus (gebied, selectie, route, laden) | `src/state.tsx` |
| Kaart (MapLibre React Native) | `src/map/SkiMap.tsx`, `src/map/nativeStyle.ts` |
| Paneel onderin (zelfgemaakt, drie standen) | `src/ui/Sheet.tsx` |
| Zoekbalk bovenin met resultaten | `src/ui/SearchBar.tsx` |
| UI-bouwstenen (knop, rij, chip, kaartje, pistebordje) | `src/ui/kit.tsx`, `src/ui/icons.tsx` |
| Hoogteprofiel (SVG) | `src/ui/ProfileChart.tsx` |
| Schermen in het paneel | `src/screens/Welcome.tsx`, `Area.tsx`, `Detail.tsx` (piste, lift, plek), `Route.tsx`, `Family.tsx`, `Track.tsx`, `Offline.tsx`, `PlaceActions.tsx`, `Where.tsx` |
| 3D-scherm (webview op de web-app) | `src/screens/Run3D.tsx` |
| Gegevens laden en bewaren | `src/data/*.ts` (gebieden, plekken, hoogtetegels, offline, opslag) |
| Familie | `src/family/api.ts`, `src/family/FamilyProvider.tsx`, `src/family/landmarks.ts` |
| Skidag opnemen | `src/tracking/recorder.ts`, `src/tracking/stats.ts` (+ test) |
| Gedeelde rekencode uit de web-app | `shared/**` (niet hier aanpassen, zie de kop van elk bestand) |
| Kleuren | `src/theme.ts` (ook `WEB_BASE`, het adres van web-app en data) |
| Build | `.github/workflows/ios.yml`, `scripts/simulator-screens.sh`, `plugins/withoutPushEntitlement.js` |

### Opslag op het toestel (belangrijk voor de overstap)

De React Native-app bewaart alles als bestanden in **`Documents/skikaart/`** (zie `src/data/storage.ts`):
`route-prefs.json`, `family.json`, `family-prefs.json`, `family-state.json`, `tracking.json`, `days-index.json`,
`offline-areas.json`, hoogtetegels in `dem/`, en gebieds- en plekbestanden.
De SwiftUI-app krijgt **dezelfde bundle-id (`nl.skikaart.app`)** en leest **dezelfde bestanden in hetzelfde formaat**.

**Maar ga er niet van uit dat de bestanden vanzelf meekomen.** De huidige app is getekend met een gratis Apple ID
(via Sideloadly), de nieuwe wordt getekend met het betaalde account van een ander team. iOS staat een update over een app
van een ander team waarschijnlijk niet toe. Dan moet de oude app eerst weg, en met hem zijn bestanden. Sideloadly past bij
gratis accounts bovendien soms de bundle-id aan. Ga van verlies uit, tenzij een test op een echte iPhone het tegendeel laat zien. Daarom:
1. **In de React Native-app** (met akkoord van de eigenaar, liefst vroeg, zodat iedereen hem nog krijgt): een knop
   "Exporteer mijn gegevens". Die deelt de JSON-bestanden uit `Documents/skikaart/` als één bestand, zonder tegels.
2. **In de SwiftUI-app** (fase 10): dat bestand importeren via "Open met" / `.fileImporter`.
3. De familiegroep kan ook gewoon opnieuw: deelnemen met de groepscode. Offline gebieden bewaar je gewoon opnieuw.

De offline kaarttegels staan in de offline-database van MapLibre Native. Komen de bestanden wel mee, dan zou die database
ook moeten werken, omdat React Native dezelfde native bibliotheek gebruikte. Controleer dat (§11).

### Huidige kleuren (`src/theme.ts`)

```
ink #12263c   ink2 #37495e   ink3 #526478   paper #ffffff   surface #f4f7fa   snow #eef3f8
line #dde5ee  track #e8eef4  focus #1a66d1  ok #147037      okBg #e6f5ec      warn #7c4308
warnBg #fef3e4  danger #d8283a
```

In SwiftUI worden dit kleuren in de asset catalog. `focus` wordt de **AccentColor**. Merkkleur hoort in de
inhoud, niet op het glas (§5).

---

## 3. Beperkingen waar je rekening mee moet houden

1. **De eigenaar heeft geen Mac, maar wel een betaald Apple Developer-account** (sinds december 2026).
   Bouwen gebeurt nog steeds op een macOS-runner van GitHub Actions. Met het account:
   - wordt de app **getekend en via TestFlight verspreid** (§9.2). De eigenaar en de familie installeren met de TestFlight-app op de iPhone.
     Windows, Sideloadly en het verlopen na 7 dagen zijn dan niet meer nodig. De App Store kan later (§9.3);
   - kan de eigenaar **elke fase op de echte iPhone testen.** Dat is belangrijk voor locatie op de achtergrond, meldingen en prestaties,
     die je in de simulator maar half kunt testen;
   - worden **pushmeldingen** mogelijk. Daarvoor is ook werk aan de familieserver nodig, in de web-app-repo (§7.7);
   - worden **app-extensies** mogelijk: een Live Activity voor Mijn skidag op het toegangsscherm en in het Dynamic Island, en widgets;
   - worden **universal links** mogelijk: gedeelde links openen dan de app in plaats van Safari (§7.9).

   **Versie 1 (fase 0–11) gebruikt van het account alleen tekenen en TestFlight.** De extra's komen in fase 12, zodat de ombouw zelf niet groter wordt.
2. **Jij kunt waarschijnlijk geen Swift bouwen.** Een cloudsessie draait op Linux, zonder Xcode en zonder SwiftUI.
   Je enige compiler is de CI-workflow. Elke push kost een build van 10 tot 20 minuten. Daarom:
   - kleine commits, vaak pushen, en de CI-log lezen (`gh api repos/<owner>/<repo>/actions/runs?branch=<branch>`, daarna de jobs en logs van die run);
   - **verzin geen API's.** Zoek elke Apple- of MapLibre-API op in de officiële documentatie voordat je hem gebruikt. §5.9 noemt namen die niet bestaan;
   - de JavaScript-kern (§7.1) kun je wel lokaal testen met Node en Vitest.
3. **Deployment target: iOS 26.0.** Alle glas-API's bestaan dan zonder `#available`. API's van iOS 27 moeten achter
   `if #available(iOS 27.0, *)` (§5.8). iOS 26 en 27 draaien op iPhone 11 en nieuwer. Zie de open vraag in §11.
4. **Xcode-versie.** Bouw met Xcode 26 of nieuwer. Voor de iOS 27-API's is Xcode 27 nodig. Controleer welke Xcode
   op de runner staat (zie de lijst met runner-images van GitHub) en zet die versie vast in de workflow.
5. **Alleen iPhone, alleen staand** (zoals nu: `supportsTablet: false`, `orientation: portrait`).

---

## 4. Doelarchitectuur

```
┌──────────────────────────────── SwiftUI (Swift) ────────────────────────────────┐
│ SkikaartApp                                                                     │
│  └ MapScreen                                                                    │
│     ├ SkiMapView (UIViewRepresentable rond MLNMapView)   ← inhoudslaag          │
│     ├ MapControls (GlassEffectContainer: skidag, familie, locatie) ← glas       │
│     └ .sheet (altijd open, detents: peek / medium / large) ← systeemglas        │
│          └ NavigationStack(path:)                                               │
│             Welkom · Gebied · Piste · Lift · Plek · Route · Familie ·          │
│             Skidag · Offline · Zoekresultaten                                   │
│  └ .fullScreenCover → Run3DView (WKWebView + systeem-NavigationStack)          │
│                                                                                 │
│ AppModel (@Observable, @MainActor)  — vervangt src/state.tsx                    │
│ Services: AreaStore · PlaceStore · DEMStore · OfflineStore · FamilyClient ·     │
│           TrackRecorder (CoreLocation) · Notifier · FileStore                   │
│ SkiCore (actor) ── JavaScriptCore ── SkiCore.js (esbuild-bundel van shared/)    │
└─────────────────────────────────────────────────────────────────────────────────┘
```

### Mappen

```
apple/
  project.yml                 # XcodeGen-projectbeschrijving (geen .xcodeproj in git)
  Skikaart/
    App/                      # SkikaartApp, AppModel, deep links
    Map/                      # SkiMapView, kaartstijl, lagen bijwerken, tikken
    Sheet/                    # sheet-inhoud per scherm
    Controls/                 # MapControls (glas), kleine bouwstenen
    Core/                     # SkiCore (JavaScriptCore-brug), Codable-typen
    Services/                 # netwerk, opslag, DEM, offline, familie, tracking, meldingen
    Resources/                # Assets.xcassets (kleuren, AccentColor, app-icoon), SkiCore.js (gegenereerd)
    Info.plist
  SkikaartTests/              # Swift Testing: SkiCore tegen gouden uitkomsten, parsers, statistiek
  core/
    entry.ts                  # wat SkiCore.js naar Swift uitvoert (globalThis.SkiCore = {...})
    build.mjs                 # esbuild → apple/Skikaart/Resources/SkiCore.js
    golden.test.ts            # Vitest: maakt en controleert gouden JSON-uitkomsten
    fixtures/                 # klein voorbeeldgebied + gouden uitkomsten
```

`shared/` blijft waar het is. `apple/core/entry.ts` importeert eruit.

---

## 5. Liquid Glass: wat je moet weten

Liquid Glass is het materiaal dat Apple in iOS 26 invoerde voor de **bedieningslaag**: de knoppen en navigatie die
boven de inhoud zweven. Standaard SwiftUI-onderdelen krijgen het vanzelf als je met de iOS 26- of 27-SDK bouwt.
Eigen views kiezen ervoor met `glassEffect(_:in:)`.

Dit hoofdstuk vat de skill samen voor deze app. Voor details: open het genoemde bestand in `docs/liquid-glass/`.

### 5.1 Beslisboom

```
Is dit een bedieningselement of navigatie dat boven de inhoud zweeft?
│
├─ Nee: een kaartje, lijstrij, grafiek, achtergrond of lopende tekst
│     → Geen glas. Effen kleur of een standaardmateriaal (.regularMaterial, …).
│
└─ Ja
   ├─ Bestaat er een systeemonderdeel voor? (navigatiebalk, toolbar-item, tabbalk,
   │  zoekveld, sheet, menu, alert, standaardknop)
   │     → Gebruik dat. Het is al glas. Zet er nooit .glassEffect() bovenop.
   │       Knoppen: .buttonStyle(.glass) voor secundair, .buttonStyle(.glassProminent) voor de hoofdactie.
   │
   ├─ Eén eigen element
   │     → .glassEffect(.regular, in: shape). Voeg .interactive() toe als een eigen view op aanraking reageert.
   │
   ├─ Meerdere eigen glaselementen dicht bij elkaar
   │     → Samen in één GlassEffectContainer.
   │       ├─ Ze verschijnen, verdwijnen of vervormen → @Namespace, .glassEffectID(_:in:) en withAnimation.
   │       └─ Losse vormen moeten als één geheel lezen → .glassEffectUnion(id:namespace:)
   │
   └─ Boven foto's of video, met vette, heldere inhoud erop
         → .clear, met een verduisterende laag eronder als het beeld fel is.
```

### 5.2 Gouden regels

1. **Glas alleen in de bedieningslaag.** Nooit op kaartjes, rijen, grafieken of achtergronden.
2. **Nooit glas op glas.** Wat op glas staat, gebruikt vulkleuren, transparantie of vibrante voorgrondstijlen, geen tweede `glassEffect`.
   Tekst op glas is `.primary`. Maak hiërarchie met grootte en gewicht, niet met `.secondary`: dat haalde op glas boven
   kaarten en foto's maar **2,3 : 1** contrast.
3. **Gebruik systeemonderdelen.** Balken, toolbar-items, zoeken, sheets en de glazen knopstijlen zijn al glas. Geef ze geen
   eigen achtergrond.
4. **Eigen glas dat dicht bij elkaar staat, gaat in één `GlassEffectContainer`.** Glas kan ander glas niet "zien". Houd de
   `spacing` van de container kleiner dan de ruimte in de layout, tenzij de vormen moeten samensmelten.
5. **Standaard `.regular`.** `.clear` alleen boven foto of video, met vette inhoud en een verduistering (ongeveer 35% zwart) bij fel beeld.
   Nooit `.clear` en `.regular` in één groep.
6. **Kleur (tint) betekent nadruk, geen versiering.** Tint hooguit één of twee hoofdacties. Merkkleur hoort in de inhoud.
7. **Binnenhoeken concentrisch.** Gebruik `ConcentricRectangle()` of `.rect(corners: .concentric)` en geef de ouder
   `.containerShape(_:)`. `.containerConcentric` bestaat niet in SwiftUI.
8. **Toegankelijkheid regelt het systeem.** Vervang glas niet zelf door iets anders bij "Verminder transparantie": het systeem
   maakt het al matter. Jouw werk: labels, contrast, eigen achtergronden en eigen animaties.
9. **Standaardmaterialen zijn voor de inhoudslaag.** Gebruik nooit `Material` of blur om glas na te maken op knoppen.
10. **Verzin geen API.** `glassEffect` heeft geen `isEnabled:`. De iOS 27-API voor de navigatiebalk heet
    `toolbarMinimizationBehavior(_:for:)`. Twijfel je, kijk in `references/01-api-reference.md` en `references/08-system-chrome.md`.

### 5.3 De kern-API (uit `references/01-api-reference.md`)

```swift
// Eén element
.glassEffect()                                            // regular, capsule
.glassEffect(.regular.tint(.accentColor))                 // nadruk
.glassEffect(.regular.interactive(), in: .circle)         // eigen tikbare view
.glassEffect(.clear, in: .rect(cornerRadius: 20))         // boven beeld, met verduistering

// Groeperen en vervormen
@Namespace private var ns
GlassEffectContainer(spacing: 12) { … }
.glassEffectID("id", in: ns)
withAnimation { state.toggle() }
.glassEffectUnion(id: "group", namespace: ns)
.glassEffectTransition(.materialize)                      // ook .matchedGeometry (standaard), .identity

// Knoppen
.buttonStyle(.glass)
.buttonStyle(.glassProminent).tint(.accentColor)
// .buttonStyle(.glass(.clear))  → pas vanaf iOS 26.1
.buttonBorderShape(.circle)     // .capsule, .roundedRectangle, .roundedRectangle(radius:)

// Concentrisch
.glassEffect(.regular, in: .rect(corners: .concentric(minimum: 12), isUniform: true))
.containerShape(.rect(cornerRadius: 28))                  // op de ouder

// Voorwaardelijk (er is géén isEnabled:)
.glassEffect(isOn ? .regular : .identity)
// of de view invoegen of weghalen binnen een container, met .glassEffectTransition(.materialize)
```

Let op:
- `glassEffect` komt **na** padding en frame.
- `.glass` en `.glassProminent` zijn verschillende typen, dus `.buttonStyle(x ? .glassProminent : .glass)` compileert niet. Maak twee takken met elk een eigen knop.
- **Nooit glas laten vervagen met `.opacity`.** Voeg de view in of haal hem weg (materialize).
- Voor een vervorming heb je alle drie nodig: één container, een `glassEffectID` in dezelfde `@Namespace` voor élke view die meedoet, en de wijziging binnen `withAnimation`.
- `safeAreaBar(edge:)` is een eigen balk die meedoet met de scroll-randeffecten. Gebruik `safeAreaInset` als er een tekstveld met focus in zit (bekend probleem met `@FocusState` sinds iOS 26.1).

Voorbeeld: kaartknoppen als één glazen geheel (zie `references/01-api-reference.md` §5):

```swift
@Namespace private var controls

GlassEffectContainer {
    VStack(spacing: 0) {
        controlButton("figure.skiing.downhill", "Mijn skidag") { … }
        controlButton("person.2.fill", "Familie") { … }
        controlButton("location.fill", "Toon mijn locatie") { … }
    }
}

func controlButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol).frame(width: 44, height: 44)
    }
    .buttonStyle(.plain)
    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
    .glassEffectUnion(id: "controls", namespace: controls)   // zelfde vorm + variant → één lichaam
    .accessibilityLabel(label)
}
```

Controleer elke SF Symbol-naam in de SF Symbols-app of de documentatie. `figure.skiing.downhill` bestaat. Neem bij twijfel een algemener symbool.

### 5.4 Systeemchrome (uit `references/08-system-chrome.md`)

- **Nooit `.glassEffect()` op een balk, toolbar-item, tabbalk of sheet.** Dat geeft glas op glas.
- **Geen eigen balkachtergronden** (`toolbarBackground(Color…)` en dergelijke).
- **Balk-iconen monochroom.** Tint alleen voor betekenis.
- Toolbar-modifiers (`sharedBackgroundVisibility`, `visibilityPriority`, `hidden`, …) horen op het `ToolbarItem`, niet op de knop erin.

**Sheets** hebben een glazen achtergrond. Op een gedeeltelijke hoogte zweven ze los van de schermranden.

```swift
.sheet(isPresented: $showDetails) {
    NavigationStack {
        DetailsList()
            .scrollContentBackground(.hidden)              // alleen List en Form: laat het glas van de sheet zien
            .navigationTitle("Details")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }     // standaard sluitknop (✕), iOS 26
                }
            }
    }
    .presentationDetents([.medium, .large])
    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
}
```

- **Zet geen `presentationBackground(_:)`.** Dat vervangt het systeemglas.
- `.presentationBackgroundInteraction(.enabled(upThrough: .medium))` werkt alleen als `.medium` een van de detents is.
- **Boven een felle kaart in donkere modus** neemt een sheet met achtergrondinteractie de helderheid van wat erachter ligt over
  (gemeten: hoofdtekst 4,2 : 1 boven een zonnige satellietkaart). Verduister dan de **achtergrond onder** de sheet
  (ongeveer 40% zwart, alleen in donkere modus, `allowsHitTesting(false)`), niet de sheet zelf.
- Een sheet knipt zijn inhoud niet af op de ronde hoeken. Laat ruimte onder de laatste rij.
- Knoppen in een sheet: een informatieve sheet krijgt de standaard ✕ (`Button(role: .close)`). Een taak-sheet krijgt Annuleer links en Gereed rechts.
- **Dialogen ontstaan uit hun knop.** Hang `.confirmationDialog` en `.alert` aan de knop die ze opent, niet aan het hele scherm.
- **iOS 27 SDK:** `controlSize`, `buttonBorderShape` en verwante modifiers worden in sheets teruggezet naar de standaard. Zet ze daarom binnen de inhoud van de sheet.
- iOS 27 (met gate): `.navigationTransition(.crossFade)` voor een sheet die invloeit, `presentationPlacement(_:)`.

**Zoeken:**
- Op de iPhone hoort zoeken **onderin** als daar ruimte is (HIG). `.searchable(text:prompt:)` op een `NavigationStack`.
  Gebruik `.searchToolbarBehavior(.minimize)` (niet `.minimized`) als zoeken niet de hoofdtaak is.
- Een zoekveld in de scrollende inhoud krijgt vanzelf de inhoudsstijl, geen glas.
- **Bouw zelf geen glazen `TextField` voor zoeken.** Op iOS 27: `.textFieldStyle(.bordered)` met `.textInputBorderShape(.capsule)` (27.0, met gate).
  `.roundedBorder` is per 27.2 verouderd.
- `.searchSuggestions { … }` en `.searchScopes(…)` werken gewoon en worden in de systeemstijl getekend.

**Scroll-randeffecten:** laat `.automatic` staan. Teken zelf geen verloop onder balken.

### 5.5 Toegankelijkheid (uit `references/05-accessibility.md`)

Het systeem past glas zelf aan bij Verminder transparantie, Verhoog contrast, Toon randen en Verminder beweging.
Daarvoor ben jij verantwoordelijk:
- **Contrast:** tekst tot 17 pt minstens **4,5 : 1**, 18 pt of vet minstens **3 : 1**, niet-tekst (iconen, randen) minstens **3 : 1**.
- **Kleur is nooit het enige signaal.** Pistekleuren hebben ook vorm (pistebordje) en tekst ("blauw", "rood").
- **VoiceOver:** elke knop een label (`.accessibilityLabel`), geselecteerde staat als trait.
- **Dynamic Type:** gebruik tekststijlen (`.font(.headline)`, …), geen vaste hoogtes. Test op de grootste toegankelijkheidsmaat.
- **Raakvlakken** minstens 44 × 44 pt.
- **Verminder beweging:** eigen animaties worden rustiger (minder vering), ze verdwijnen niet.
- De gebruiker kiest in iOS zelf hoe helder of getint glas is. De app kan dat niet uitlezen, en standaardglas volgt het vanzelf.

### 5.6 Prestaties (uit `references/06-performance.md`)

- Eén container per cluster, niet meer. Weinig glaseffecten tegelijk op het scherm.
- **Geen glas in lijst- of rasterrijen.**
- Meten met de Instruments "SwiftUI" en "Animation Hitches", in een releasebuild, op het oudste ondersteunde toestel (iPhone 11). Kan alleen de eigenaar met een Mac. Zonder Mac: houd de structuurregels aan.

### 5.7 Antipatronen (uit `references/07-anti-patterns.md`, met ❌/✅-voorbeelden)

1. Glas op inhoud · 2. Glas op glas · 3. Glas dicht bij elkaar zonder gedeelde container · 4. Systeemchrome opnieuw glas geven ·
5. Eigen balkachtergronden · 6. Glas namaken met materialen of blur · 7. Glas weghalen bij Verminder transparantie ·
8. Verzonnen API · 9. Vaste binnenhoeken · 10. Glas laten vervagen met opacity · 11. Een vervorming waar een stuk aan ontbreekt ·
12. Container-spacing die knoppen per ongeluk laat samensmelten · 13. Alles tinten · 14. Een destructieve actie als prominente hoofdactie ·
15. `.clear` zonder de voorwaarden · 16. Interactief glas op dingen die niemand aanraakt · 17. De sheet-achtergrond overschrijven ·
18. Dialogen aan het scherm in plaats van aan de knop · 19. Glazen knoppen in de bottom accessory van de tabbalk ·
20. Zelfgebouwde chrome die iOS 27 al levert · 21. iOS 27-API's zonder gate op een 26-target · 22. Een eigen "Sign in with Apple"-knop.

**De huidige app doet nummer 6** (wit op 94% plus schaduw als nep-glas, `C.glass` in `src/theme.ts`) en heeft een eigen paneel in plaats van een systeemsheet. Dat neem je dus níet mee.

### 5.8 iOS 27 en gates (uit `references/09-…` en `references/10-…`)

- iOS 27 heeft **geen nieuwe glas-API's**. Het materiaal zelf is wel automatisch verfijnd.
- Nieuwe chrome-API's, alle **iOS 27.0+** en dus achter een gate op een 26-target: `toolbarMinimizationBehavior(_:for:)`, `visibilityPriority(_:)`,
  `ToolbarOverflowMenu`/`toolbarOverflowMenu(content:)`, `.topBarPinnedTrailing`, `TabRole.prominent`, `NavigationTransition.crossFade`,
  `presentationPlacement(_:)`, `textInputBorderShape(_:)`, `PickerStyle.tabs`.
- `UIDesignRequiresCompatibility` wordt genegeerd bij bouwen met de 27-SDK. Zet het niet in Info.plist.

Drie manieren van gaten (uit `references/08-system-chrome.md` §9):

```swift
// a. Op waarde: het type bestaat al, alleen een lid is nieuw
private var placement: ToolbarItemPlacement {
    if #available(iOS 27.0, *) { return .topBarPinnedTrailing }
    return .topBarTrailing
}

// b. Op view: een nieuwe modifier
extension View {
    @ViewBuilder func capsuleInput() -> some View {
        if #available(iOS 27.0, *) { self.textFieldStyle(.bordered).textInputBorderShape(.capsule) }
        else { self }
    }
}

// c. Hele toolbar: een nieuwe ToolbarContent-modifier → vertak waar de toolbar hangt, in een ViewModifier
```

### 5.9 Namen die níet bestaan

| Fout | Gebruik |
|---|---|
| `glassEffect(_:in:isEnabled:)` | Wissel naar `.identity`, of voeg in of haal weg |
| `glassEffectTransition(_:isEnabled:)` | `glassEffectTransition(_:)` |
| `.rect(cornerRadius: .containerConcentric)` | `.rect(corners: .concentric)` of `ConcentricRectangle()` + `containerShape(_:)` |
| `scrollExtensionMode(_:)` | `backgroundExtensionEffect()` |
| `toolbarMinimizeBehavior(_:for:)` | `toolbarMinimizationBehavior(_:for:)` |
| `TabViewBottomAccessoryPlacement.collapsed` | `.inline` |
| `SearchToolbarBehavior.minimized` | `.minimize` |
| `ToolbarSpacer(spacing:)` | `ToolbarSpacer(.fixed, placement: …)` |
| `Glass.opacity(_:)` | Bestaat niet. Glas niet laten vervagen. |
| `Button { … }.sharedBackgroundVisibility(.hidden)` | `ToolbarItem { … }.sharedBackgroundVisibility(.hidden)` |
| `ToolbarItem { DefaultToolbarItem(…) }` | `DefaultToolbarItem(kind:placement:)` direct in `.toolbar { }` |
| `.glassProminent.tint(.blue)` | `.buttonStyle(.glassProminent).tint(.blue)` |

### 5.10 De linter

`docs/liquid-glass/scripts/check_glass.py` controleert Swift-bestanden. Het script gebruikt alleen de standaardbibliotheek van Python, dus het draait ook op Linux:

```bash
python3 docs/liquid-glass/scripts/check_glass.py apple/Skikaart --target 26.0
```

Het meldt `error` (compileert niet of is fout), `warn` (ontwerpregel overtreden, of een API zonder gate die nieuwer is dan het target)
en `info` (migratie de moeite waard). **Draai hem voor elke commit met Swift-wijzigingen, en ook in CI (§9).** Hij moet zonder `error` en `warn` eindigen.

### 5.11 Voorbeelden om van te leren

In `docs/liquid-glass/examples/` staan complete schermen. Het meest relevant:
- `09-HealthTodayScreen.swift`: app-schil, zwevend actiemenu, inhoudskaartjes zonder glas, iOS 27-gates;
- `04-PhotoDetailScreen.swift`: zwevende glazen toolbar met vervorming en een sluitknop;
- `06-ChatScreen.swift`: invoerveld in `safeAreaInset` (vanwege het `@FocusState`-probleem);
- `08-LoginScreen.swift`: echte `NavigationStack`-chrome, materiaal-velden, `safeAreaBar`.

Ze verwijzen naar een "Gallery"-app die niet is meegekopieerd. Die heb je niet nodig.

---

## 6. Ontwerp per scherm

Leidraad: **Apple Kaarten op iOS 26/27.** Een kaart over het hele scherm, een paar zwevende glazen knoppen, en één
systeemsheet die altijd open blijft en drie hoogtes heeft.

### 6.1 Overzicht: laag per element

| Element | Nu (React Native) | Straks (SwiftUI) | Laag |
|---|---|---|---|
| Kaart | `SkiMap` (MapLibre RN) | `SkiMapView`: `UIViewRepresentable` rond `MLNMapView`, `.ignoresSafeArea()` | Inhoud |
| Knoppenkolom rechtsboven | Wit 94% + schaduw | `MapControls`: één `GlassEffectContainer`, drie knoppen met `glassEffectUnion` (§5.3) | **Glas (eigen)** |
| Skidag-knop tijdens opnemen | Rood stipje | Zelfde knop met `.glassEffect(.regular.tint(.red).interactive(), …)`: rood als **betekenis** ("bezig met opnemen"), plus VoiceOver-label | Glas, getint |
| Familie-teller | Blauw badge | Klein badge-overlay (vulkleur), geen glas | Op glas: vulkleur |
| Zoekbalk bovenin | Wit 94% capsule | **Weg uit de bovenkant.** Zoeken komt bovenin de sheet, zoals in Kaarten (§6.3) | Systeem |
| Zoekresultaten | Wit vlak onder de balk | Lijst in de sheet (sheet gaat naar `.large`) | Inhoud in systeemsheet |
| Paneel onderin | Eigen `Sheet.tsx`, wit | **Systeem-`.sheet`**, altijd open: `.interactiveDismissDisabled()`, detents `[.height(peek), .medium, .large]` met `selection:`-binding, `.presentationBackgroundInteraction(.enabled(upThrough: .medium))` | **Systeemglas** |
| Navigatie in het paneel | `view`-switch in `App.tsx` | `NavigationStack(path:)` in de sheet, met de systeem-terugknop | Systeem |
| Gebied sluiten | Eigen ✕-rondje | `ToolbarItem(placement: .cancellationAction) { Button(role: .close) { … } }` | Systeem |
| Tabs Pistes/Liften/Plekken | Eigen segmenten | `Picker(…).pickerStyle(.segmented)` | Systeem |
| Kleurfilter-chips | Grijze chips | Horizontale `ScrollView` met knoppen `.buttonStyle(.bordered)`, actief = `.borderedProminent`. **Geen glas** (staat op de glazen sheet) | Inhoud |
| Lijstrijen (pistes, liften, plekken, gebieden) | `Row` | `List` met `.scrollContentBackground(.hidden)`, of `LazyVStack` in een `ScrollView`. Pistebordje links | Inhoud |
| Hoofdknoppen in de sheet ("Route", "Bewaar", "Start opnemen") | Donkere knop | `.buttonStyle(.borderedProminent)` (één per scherm), de rest `.bordered`. **Geen `.glassProminent` in de sheet:** dat is glas op glas. | Inhoud |
| Destructief (stoppen, verwijderen, groep verlaten) | Rode tekst | `Button(role: .destructive)`, met de bevestiging aan de knop zelf | Inhoud |
| Hoogteprofiel | SVG + eigen slepen | **Swift Charts**: `AreaMark`/`LineMark` met kleur per steilheid, `chartXSelection(value:)` om te schuiven; de cursor op de kaart volgt | Inhoud |
| Kaartjes (offline, waarschuwingen) | `Card` | `GroupBox` of een effen afgeronde vorm met `.background(.background.secondary, in: .rect(cornerRadius: 16))` | Inhoud |
| 3D / vlucht | `Modal` fullscreen + nep-glas balk | `.fullScreenCover` met `NavigationStack { Run3DWebView() }`, `.navigationTitle("3D · …")` inline, ✕ via `Button(role: .close)` in de toolbar | Systeemchrome |
| Delen | Eigen deelknop | `ShareLink` | Systeem |
| Bevestigingen | `Alert` | `.confirmationDialog` / `.alert` **aan de knop** | Systeem |

### 6.2 De sheet

- Drie hoogtes, in lijn met nu: **peek** (alleen de kop, ongeveer 150 pt), **medium** en **large**.
  `presentationDetents(_:selection:)` met een `@State var detent` in `AppModel`, zodat de app zelf de hoogte kan zetten (`snapSheet` in `src/state.tsx` doet dat nu).
- **De kaart blijft bedienbaar** tot en met medium (`presentationBackgroundInteraction`).
- De sheet sluit nooit (`interactiveDismissDisabled()`).
- Andere sheets en de `fullScreenCover` worden **vanuit de inhoud van de sheet** geopend. Op iOS staan geneste sheets in de eerste sheet, niet ernaast.
- Kaartknoppen: zorg dat ze niet onder de sheet verdwijnen bij medium. Ze staan rechtsboven, dus dat gaat meestal vanzelf. Test het in de schermafdrukken.
- Wanneer een nieuw scherm opent (gebied, piste, route), gaat het scrollen terug naar boven en sluiten Familie en Skidag. Dat is het gedrag van nu (`App.tsx`), neem het over.

### 6.3 Zoeken

Zoals in Kaarten: een zoekveld **bovenin de sheet**, ook zichtbaar bij peek. Bij focus gaat de sheet naar `.large` en
komen de resultaten (Pistes / Liften / Plekken / Skigebieden) in de sheet. Placeholder zoals nu: "Zoek piste, lift, hut of gebied"
in een gebied, anders "Zoek skigebied of dorp".

Maak in fase 3 eerst een **proefversie van twee varianten** en kies met de schermafdrukken:
- (a) `.searchable(text:prompt:)` op de `NavigationStack` in de sheet;
- (b) een eigen kop met `TextField` in de systeemstijl: `.textFieldStyle(.bordered)` + `.textInputBorderShape(.capsule)` op iOS 27 (met gate), anders `.textFieldStyle(.roundedBorder)`.
  **Geen glas op dit veld**, want het staat al op de glazen sheet.

### 6.4 Kaartknoppen

- Rechtsboven, binnen de veilige zone. Volgorde zoals nu: Mijn skidag, Familie, Mijn locatie.
- Eén `GlassEffectContainer`, knoppen van 44 × 44 pt, `glassEffectUnion` zodat ze als één verticale capsule lezen (zoals de knoppen in Kaarten).
- Overweeg een vierde knop **Kompas/Noorden** alleen als MapLibre er zelf geen toont. Dubbel is niet de bedoeling.
- Als een knop verschijnt of verdwijnt (bijvoorbeeld "terug naar mijn gebied"): `glassEffectID` in dezelfde namespace en `withAnimation`.

### 6.5 Typografie en kleur

- Systeemlettertype met tekststijlen. Titels: `.title2.bold()`. Lijstrijen: `.body` / `.subheadline`.
- AccentColor = `#1a66d1`. De inktkleuren (`ink`, `ink2`, `ink3`) alleen in de inhoud. Op glas: `.primary`.
- Licht of donker: zie de open vraag in §11. Begin licht, zoals nu (`UIUserInterfaceStyle = Light`). Als donkere modus erbij komt,
  geldt de regel van de verduistering onder de sheet (§5.4), omdat de winterkaart licht blijft.

---

## 7. Technische onderdelen

### 7.1 SkiCore: `shared/` in JavaScriptCore

**Doel:** dezelfde rekencode als de web-app, zonder hem te porten.

1. `apple/core/entry.ts` importeert de functies die de app nodig heeft uit `shared/` en zet ze op `globalThis.SkiCore`. Kijk in `src/` welke de
   React Native-app gebruikt:
   - zoeken: `prepare`, `searchAreas`, `nearestArea`, `pointInShape`, `filterRuns`, `filterLifts`, `searchPois`;
   - gegevens: `groupRuns`, `listedRuns`, `listedLifts`, `mergeAreaData`, `nearbyAreas`, `areasInView`, `poisFromTile`, `dedupePois`, `annotatePois`;
   - hoogte en route: `rgbaToHeights`, `densify`, `profileStats`, `profilePaths`, `sampleEndHeights`, `buildGraph`, `findRoute`, `summarizeRoute`, `runStartEndpoint`, `liftBottomEndpoint`;
   - kaart: `baseStyle`, `skiLayers`, `worldAreaLayers` (alleen de pure functies die JSON teruggeven; zie §7.2);
   - teksten: `shared/ui/format.ts`, `shared/ui/labels.ts`, `shared/share.ts`, `shared/lifts.ts`, `shared/difficulty.ts`;
   - vlucht: `planFlight`, `frameAt`.
2. `apple/core/build.mjs`: esbuild, `format: "iife"`, `platform: "neutral"`, target `es2020`, één bestand naar
   `apple/Skikaart/Resources/SkiCore.js`. Voeg `esbuild` toe als devDependency en een script `"build:core"` in `package.json`.
   Het bestand is gegenereerd. Zet het in `.gitignore` en bouw het in CI vóór `xcodegen`.
3. **Swift doet alle I/O.** JavaScriptCore heeft geen `fetch`, `setTimeout`, `AbortController` of bestandssysteem. Roep daarom alleen
   pure functies aan. Waar een `shared/`-functie zelf `fetch` doet (`loadAreaPois`, `loadSkiAreaIndex`, `currentVectorTemplate`, `saveOffline`, …),
   bouw je dat I/O-schilletje opnieuw in Swift en roep je de pure binnenfuncties aan (bijvoorbeeld per tegel `poisFromTile`).
   De React Native-app doet in `src/data/` al hetzelfde. Gebruik die als voorbeeld.
4. **Asynchrone functies met een hoogtecallback** (`sampleEndHeights`, `profileStats`, `runStartEndpoint`, `planFlight`):
   geef een **synchrone** JS-functie mee die Swift levert (`@convention(block)`). Swift laadt eerst de nodige hoogtetegels (§7.4),
   zodat de callback direct antwoord kan geven. De promise lost dan op in dezelfde aanroep. JavaScriptCore draait de microtasks
   af als de buitenste API-aanroep terugkeert. Lees het resultaat via `then` met een Swift-block,
   of gebruik `JSValue(newPromiseIn:fromExecutor:)` als je echt asynchroon moet terugroepen.
5. **`SkiCore` is een Swift `actor`** met één `JSContext`. Een `JSContext` is niet thread-veilig, dus alles loopt via die actor.
   Gegevens gaan als JSON-strings heen en weer (`JSONEncoder`/`JSONDecoder` met `Codable`-typen die `shared/types.ts` volgen).
   **Houd grote gegevens in JavaScript:** laad een gebied één keer in de context (`SkiCore.loadArea(id, json)`) en vraag daarna alleen
   afgeleide resultaten op, zoals lijsten en routes. Stuur niet steeds de hele GeoJSON over de brug.
6. **Gouden tests.** `apple/core/golden.test.ts` (Vitest, draait op Linux) voert de entry-functies uit op een klein voorbeeldgebied
   in `apple/core/fixtures/` en schrijft de uitkomsten als JSON. `SkikaartTests` (Swift Testing, draait in CI op macOS) laadt
   `SkiCore.js` in JavaScriptCore, voert hetzelfde uit en vergelijkt. Zo weet je dat de brug klopt.
7. Prestatie: JavaScriptCore draait in een app zonder JIT, net als Hermes in de huidige app. Routeplannen moet dus even snel zijn als nu.
   Meet het in de simulator (log de tijd) voor het grootste gebied dat je kunt vinden.

### 7.2 Kaart: MapLibre Native iOS

- Pakket: **MapLibre Native voor iOS via Swift Package Manager.** Zoek de huidige SPM-URL en versie op in de documentatie van MapLibre
  (de distributie-repo heet bij schrijven `maplibre/maplibre-gl-native-distribution`; controleer dat). Zet de versie vast in `project.yml`.
- `SkiMapView: UIViewRepresentable` met een `Coordinator` als `MLNMapViewDelegate`. Gebruik MapLibre's eigen SwiftUI-DSL niet, tenzij die bewezen stabiel is.
- **Stijl:** laat `SkiCore` de volledige stijl-JSON maken (zelfde logica als `src/map/nativeStyle.ts`: `baseStyle("", DEM_TILE_URL)` zonder de
  `contours`-bron, plus `skiLayers(rc)` en `worldAreaLayers()`, met lege GeoJSON-bronnen). Schrijf hem naar een tijdelijk bestand en laad hem met `styleURL`.
- **Bijwerken zonder de stijl te herladen:** de data van GeoJSON-bronnen via `MLNShapeSource.shape` (GeoJSON-`Data` → `MLNShape(data:encoding:)`),
  filters en paint-eigenschappen van lagen via `NSExpression`. Een JSON-expressie uit `shared/` zet je om met `NSExpression(mglJSONObject:)`.
  Controleer die API in de MapLibre-documentatie. Zie `SkiMap.tsx` voor welke bronnen en lagen er zijn: wereldgebieden, gebied, selectie, cursor,
  route, familie, plekken, track. Zie `nativeStyle.ts` voor het kleurfilter (`withColorFilter`) en de selectiegloed (`withSelection`).
- **Tikken:** `visibleFeatures(at:styleLayerIdentifiers:)` op de getikte plek, en vertaal naar dezelfde `MapPick`-soorten als in `SkiMap.tsx`
  (`run`, `lift`, `area`, `poi`, `cluster`). De logica van `onPick` en `onMapPress` in `App.tsx` gaat naar `AppModel`.
- **Camera:** `flyTo` en de padding voor de sheet. Geef de kaart een `contentInset` onderaan ter hoogte van de sheet, zodat geselecteerde pistes
  niet onder de sheet vallen. Werk die bij als de detent verandert.
- Eigen locatie: `showsUserLocation`.
- Naamsvermelding: de attributie van OpenStreetMap, OpenSkiMap en OpenFreeMap moet zichtbaar blijven. Zet de attributieknop van MapLibre zo
  dat de sheet hem niet bedekt, of toon de attributie in de sheet (zoals nu in de `Fine`-regels).

### 7.3 Gegevens en opslag

- `FileStore`: dezelfde map `Documents/skikaart/` en dezelfde bestandsnamen en JSON-vormen als `src/data/storage.ts`, zodat bestaande installaties
  hun gegevens houden (§2). Schrijf een test die een voorbeeldbestand van elk type inleest.
- `AreaStore`: skigebiedenindex en gebiedsbestanden van `WEB_BASE` (zie `src/data/areas.ts` en `shared/data/skiAreas.ts`). Eerst uit de cache,
  dan van het netwerk, met de melding "Geen verbinding: dit zijn de bewaarde gegevens op je toestel."
- `PlaceStore`: plekken uit vectortegels (zie `src/data/places.ts`). Swift haalt de tegels op, `SkiCore.poisFromTile` ontleedt ze.
- `WEB_BASE` = `https://ski-app.skikaart.workers.dev/`, op één plek in Swift (en `scripts/sync-shared.mjs` leest hem nu uit `src/theme.ts`; pas dat
  script aan als `src/theme.ts` verdwijnt).

### 7.4 Hoogtes (DEM)

- `DEMStore`: Terrarium-PNG-tegels (URL-sjabloon `DEM_TILE_URL` in `shared/data/elevation.ts`, zoom `DEM_ZOOM`), bewaard in `Documents/skikaart/dem/`.
- Ontcijferen in Swift met `CGImage` naar RGBA-bytes, daarna `rgbaToHeights` (of de formule `decodeTerrarium` in Swift: één regel).
- Een synchrone `elevation(lon, lat)` voor SkiCore, nadat de tegels van het gebied geladen zijn (§7.1 punt 4).

### 7.5 Offline bewaren

- Kaarttegels: `MLNOfflineStorage` met een `MLNTilePyramidOfflineRegion` (zoom 10–15, zoals `src/data/offline.ts`) voor de bbox van het gebied.
- Pistes, plekken en hoogtetegels: in `FileStore`.
- Voortgang zoals nu: fase "gegevens" en daarna fase "kaart", met procent en bytes. `offline-areas.json` blijft het overzicht.

### 7.6 Mijn skidag (tracking)

- CoreLocation: `CLLocationUpdate.liveUpdates()` met een `CLBackgroundActivitySession` (iOS 17+), of klassiek `CLLocationManager` met
  `allowsBackgroundLocationUpdates = true`. Info.plist: `UIBackgroundModes` = `location`, plus de twee teksten van nu
  (`NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription`, zie `app.json`).
- Statistiek: `src/tracking/stats.ts` (met test) komt niet uit de web-app. Porteer hem naar Swift en neem de testgevallen uit `stats.test.ts` over,
  of zet hem in de SkiCore-bundel. Kies Swift: hij draait op de achtergrond bij elke locatie-update.
- Opslag: `tracking.json` en `days-index.json` in hetzelfde formaat.
- Vraag toestemming voor meldingen pas als het opnemen loopt (zoals nu, commit `b70851b`).

### 7.7 Familie

- `FamilyClient`: porteer `src/family/api.ts` (`URLSession`, zelfde paden en JSON). `FamilyProvider.tsx` wordt een `@Observable FamilyModel`
  (peilen, eigen positie versturen, ontmoetingspunt, dagplanning). Tijdens het opnemen gaat de positie ook op de achtergrond mee.
- **Versie 1:** lokale meldingen bij nieuws (`UNUserNotificationCenter`), zoals nu. Ze werken zolang de app draait, ook op de
  achtergrond tijdens het opnemen. Nog zonder push-entitlement.
- **Fase 12: echte pushmeldingen** (APNs), zodat nieuws in de groep ook binnenkomt als de app dicht is. Wat nodig is:
  - de Push Notifications-capability in `project.yml` (entitlement `aps-environment`);
  - een APNs-sleutel (`.p8`) in het account;
  - de app registreert zijn apparaattoken bij de familieserver;
  - de familieserver verstuurt de meldingen. **Dat is code in de web-app-repo (`Ski-app`), niet in deze repo.**
    Controleer of die server (een Cloudflare Worker op `workers.dev`) APNs kan aanroepen. APNs eist HTTP/2 en een JWT die met ES256 is ondertekend.
- Uitnodigingslinks `skikaart://familie/<CODE>`.

### 7.8 3D en vlucht

- `WKWebView` als `UIViewRepresentable` met de URL uit `Run3D.tsx`: `${WEB_BASE}#embed3d=<areaId>|<group>` plus `&vlieg=1`.
- Neem de foutafhandeling over: code -999 negeren; na `webViewWebContentProcessDidTerminate` één keer vanzelf herladen, daarna een melding met "Opnieuw";
  JavaScript-fouten doorsturen naar de log (`FORWARD_ERRORS` in `Run3D.tsx`) via een `WKScriptMessageHandler`.
- Chrome: systeem-`NavigationStack` met titel en ✕ (§6.1). Geen eigen glas.

### 7.9 Delen, deep links en testargumenten

- Delen met `ShareLink`. Teksten en links uit `shared/share.ts` via SkiCore.
- `.onOpenURL` voor `skikaart://…` met dezelfde patronen als `useDeepLinks` in `App.tsx`.
- `-skikaartStart "gebied/…"` lees je met `UserDefaults.standard.string(forKey: "skikaartStart")`. Een launch-argument komt in het argumentdomein
  van `UserDefaults`. Zo blijft `scripts/simulator-screens.sh` werken.
- URL-schema `skikaart` in Info.plist.
- **Fase 12: universal links.** Links naar de web-app (zie `sharedLink` in `shared/share.ts`) openen dan de app. Nodig: de
  capability Associated Domains (`applinks:<domein>`) en een bestand `/.well-known/apple-app-site-association` dat de web-app
  serveert, met daarin team-id en bundle-id. Dat is werk in `Ski-app`. Een eigen domein is waarschijnlijk netter dan `workers.dev`
  (open vraag, §11). De app vertaalt de web-URL (hash-formaat van `parseShared`) naar dezelfde acties als de `skikaart://`-links.

---

## 8. Fasering met acceptatiecriteria

Elke fase eindigt met: CI groen, linter schoon (`--target 26.0`), schermafdrukken uit de simulator bekeken, en een korte notitie in de commit.
De React Native-app blijft in elke fase gewoon bouwen.

| Fase | Wat | Klaar als |
|---|---|---|
| **0. Fundering** | `apple/project.yml` (XcodeGen, target iOS 26.0, bundle-id `nl.skikaart.app`, team-id, iPhone, staand), lege `SkikaartApp`, AccentColor en kleuren, app-icoon uit `assets/icon.png`, CI-job `native` (§9): tests, simulator-schermafdruk, **getekende build naar TestFlight** (§9.2) | Schermafdruk van een leeg scherm in CI; de eigenaar installeert de lege app via TestFlight; Xcode-versie vastgezet |
| **1. SkiCore** | `apple/core/` (entry, build, gouden tests), `SkiCore`-actor, Codable-typen | Vitest maakt gouden uitkomsten; de Swift-tests in CI geven exact dezelfde resultaten |
| **2. Kaart** | `SkiMapView` met basisstijl, wereldgebieden, een gebied openen, pistes en liften in kleur, tikken, eigen locatie | Schermafdruk van `-skikaartStart gebied/<id>` toont het gebied zoals de huidige app |
| **3. Schil** | Altijd-open sheet met drie detents, `NavigationStack`, zoeken (proef a/b, §6.3), glazen kaartknoppen (§6.4), Welkom en Gebied (tabs, kleurfilter, buurgebieden) | Zoeken, gebied openen en sluiten, kleurfilter werken; de checklist (§10) is groen voor deze schermen |
| **4. Details** | Piste (profiel met Swift Charts, cursor op de kaart, tags), Lift, Plek, "Waar ben ik?", delen | Deep link `…/piste/<groep>` geeft het juiste profiel; schuiven over het profiel beweegt de cursor |
| **5. Route** | Van/naar kiezen (ook "Kies op de kaart"), voorkeur (bewaard in `route-prefs.json`), stukken, actieve stuk op de kaart | Deep link `…/route/<a>-<b>` geeft dezelfde route als de React Native-app |
| **6. Offline** | Bewaar voor offline, voortgang, verwijderen, gebruik zonder netwerk | Na bewaren werkt een gebied in de simulator met netwerk uit |
| **7. Skidag** | Opnemen op de achtergrond, statistiek, dagen, meldingstoestemming | `skikaart://skidag/start` + gesimuleerde route geeft afdalingen en kilometers; Swift-tests overgenomen uit `stats.test.ts` slagen |
| **8. Familie** | Groep aanmaken en bijwerken, uitnodiging, leden op de kaart, ontmoetingspunt, dagplanning, lokale meldingen | Werkt met dezelfde groep als de web-app |
| **9. 3D** | `fullScreenCover` met WKWebView, vlucht, foutafhandeling | Deep link `…/vlucht/<groep>` toont de vlucht |
| **10. Afronding** | Import van het exportbestand (§2), toegankelijkheid (§5.5), volledige checklist (§10), README bijgewerkt (installeren via TestFlight) | Alle punten van §10 afgevinkt |
| **11. Overstap** *(alleen na akkoord van de eigenaar)* | CI bouwt alleen nog native (TestFlight-upload en schermafdrukken), de React Native-code en de Sideloadly-instructies gaan weg, `AGENTS.md` beschrijft het nieuwe project | De eigenaar en de familie gebruiken de nieuwe app via TestFlight en de eigenaar keurt goed |
| **12. Extra's met het betaalde account** *(elk los, na akkoord)* | a) **Live Activity voor Mijn skidag**: ActivityKit plus een widget-extensie, met de tijd, afdalingen en kilometers op het toegangsscherm en in het Dynamic Island; gedeelde gegevens via een App Group. b) **Pushmeldingen familie** (§7.7). c) **Universal links** (§7.9). d) Eventueel een widget "Mijn skidag vandaag" | Per onderdeel getest op de iPhone van de eigenaar |

Volgorde: 0 → 1 → 2 → 3 moeten na elkaar. Daarna kunnen 4 tot en met 9 in elke volgorde, maar 5 en 6 hangen van 4 af (hoogtes).

---

## 9. Build en CI

### 9.1 De CI-job

Breid `.github/workflows/ios.yml` uit met een job `native`. Laat de bestaande jobs staan tot fase 11.

```yaml
  native:
    needs: check
    runs-on: macos-latest          # of een vaste macos-versie met de gewenste Xcode
    timeout-minutes: 60
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 22, cache: npm }
      - run: npm ci
      - run: npm run build:core                       # esbuild → apple/Skikaart/Resources/SkiCore.js
      - name: Xcode kiezen
        run: sudo xcode-select -s /Applications/Xcode_<versie>.app   # controleer welke er op de runner staan
      - run: brew install xcodegen
      - run: cd apple && xcodegen generate
      - name: Tests
        run: |
          set -o pipefail
          xcodebuild test -project apple/Skikaart.xcodeproj -scheme Skikaart \
            -destination 'platform=iOS Simulator,name=<iPhone-model>' | tail -n 80
      - name: Bouwen voor iPhone (zonder ondertekening)
        run: |
          set -o pipefail
          xcodebuild -project apple/Skikaart.xcodeproj -scheme Skikaart -configuration Release \
            -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build | tail -n 60
      # daarna: .ipa maken zoals in de job "ipa", simulatorbuild + scripts/simulator-screens.sh, artifacts uploaden
```

In de job `check` (Ubuntu) komen erbij:

```yaml
      - run: npm run build:core
      - run: npx vitest run apple/core
      - run: python3 docs/liquid-glass/scripts/check_glass.py apple/Skikaart --target 26.0 --strict
```

Controleer wat `--strict` doet met `--help` voordat je het aanzet.

Aandachtspunten:
- Haal SPM-pakketten op met herhaling bij netwerkfouten, zoals de huidige job doet (`-resolvePackageDependencies` in een lus).
- `scripts/simulator-screens.sh` installeert de app, geeft toestemmingen en start met `-skikaartStart`. Pas het aan voor het pad van de native build en hergebruik de rest.
- Artifactnamen in de overgangsfase: `Schermafdrukken-native`. De ongetekende `.ipa` is niet meer nodig zodra TestFlight werkt (§9.2).

### 9.2 Tekenen en TestFlight (betaald account)

Doel: elke push naar `main` (of een handmatige run) zet een getekende build in TestFlight. Pull requests en andere branches bouwen
alleen voor de simulator. Die hebben geen geheimen nodig.

**Eenmalig, door de eigenaar** (een agent kan dit niet en hoort de waarden niet te zien):
1. In App Store Connect een app aanmaken: naam "Skikaart", bundle-id `nl.skikaart.app`. Registreer de bundle-id eerst onder
   Certificates, Identifiers & Profiles als dat niet automatisch gaat.
2. Een **App Store Connect API-sleutel** maken (Users and Access → Integrations, rol App Manager). Noteer de Issuer ID en de Key ID, en download de `.p8`.
3. In GitHub, bij de repo-instellingen → Secrets and variables → Actions, deze geheimen toevoegen: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`
   (de inhoud van het `.p8`-bestand). De team-id is niet geheim en komt in `project.yml` (`DEVELOPMENT_TEAM`).
4. In TestFlight testers toevoegen. **Interne testers** (gebruikers van het eigen App Store Connect-team, tot 100) kunnen meteen testen.
   **Externe testers** (bijvoorbeeld familie via een openbare link) hebben eerst een korte Beta App Review van Apple nodig.

**In de workflow** (controleer elke vlag in `man xcodebuild` en de documentatie van Apple voordat je hem gebruikt):
- Het `.p8`-geheim naar een tijdelijk bestand schrijven, en dat bestand aan het eind van de job weer verwijderen.
- Buildnummer: `CURRENT_PROJECT_VERSION=${{ github.run_number }}`. Versie uit `project.yml` (`MARKETING_VERSION`).
- `xcodebuild archive … -allowProvisioningUpdates -authenticationKeyPath <p8> -authenticationKeyID … -authenticationKeyIssuerID …`
  met automatische signing, daarna `xcodebuild -exportArchive -exportOptionsPlist <plist>`. In die plist: `method` = `app-store-connect`
  en `destination` = `upload`. Zo komt de build in App Store Connect en daarna in TestFlight.
- `ITSAppUsesNonExemptEncryption = NO` in Info.plist (staat nu al in `app.json`). Dan vraagt TestFlight niet bij elke build naar encryptie.
- Alternatief: **Xcode Cloud** (bij het account inbegrepen, met een beperkt aantal rekenuren per maand). Niet nodig. GitHub Actions werkt al,
  en Xcode Cloud instellen kan grotendeels alleen vanuit Xcode op een Mac.

### 9.3 Later naar de App Store (optioneel)

Niet nodig voor familiegebruik: TestFlight is genoeg (een build blijft 90 dagen geldig, en elke push maakt een nieuwe).
Gaat de app ooit de App Store in, dan zijn er extra eisen:
- een privacymanifest `PrivacyInfo.xcprivacy` met de verplichte redenen voor bijvoorbeeld `UserDefaults` en bestandsdatums;
- privacylabels in App Store Connect: locatie en de gegevens van de familiegroep;
- een duidelijke reden voor locatie "Altijd" (de teksten uit `app.json` zijn een goed begin);
- schermafdrukken;
- de naamsvermelding van de kaartbronnen;
- volgens de skill: **vanaf april 2027 de iOS 27-SDK** (Xcode 27) en schermafdrukken voor iPhone Duo.

---

## 10. Controle en "klaar"

Per wijziging:
- [ ] `python3 docs/liquid-glass/scripts/check_glass.py apple/Skikaart --target 26.0` zonder `error` en `warn`.
- [ ] `npm test` en `npx tsc --noEmit` slagen (de React Native-app en `shared/` mogen niet breken).
- [ ] CI groen. Bekijk de schermafdrukken echt en vergelijk ze met die van de React Native-app.

Voor elke fase vanaf 3 de checklist uit `docs/liquid-glass/checklists/pre-ship-checklist.md`, toegespitst op deze app:

**Lagen**
- [ ] Glas alleen op de kaartknoppen (en straks eventueel andere zwevende bediening). Nergens op rijen, kaartjes, chips, grafieken.
- [ ] Niets met `.glassEffect()` in of op de sheet, de toolbar of het zoekveld.
- [ ] Geen `presentationBackground`, geen `toolbarBackground(Color…)`.

**API**
- [ ] Geen verzonnen namen (§5.9). iOS 27-API's achter een gate.
- [ ] Kaartknoppen in één `GlassEffectContainer`. Vervormingen hebben container, ID's en `withAnimation`.
- [ ] Glas wordt ingevoegd of weggehaald, nooit vervaagd met `.opacity`.

**Kleur**
- [ ] Hooguit één prominente knop per scherm. Tint op glas alleen als betekenis (rood = opnemen).
- [ ] Destructief met `role: .destructive`, nooit als prominente hoofdactie.

**Toegankelijkheid**
- [ ] Verminder transparantie: glas wordt vanzelf mat (geen eigen vervanging).
- [ ] Verhoog contrast en Toon randen: de kaartknoppen blijven zichtbaar.
- [ ] Grootste tekstmaat: niets afgekapt in de sheet of op de knoppen.
- [ ] VoiceOver: elke knop een label. "Mijn skidag, bezig met opnemen" en "Familie, N op de kaart" zoals nu.
- [ ] Kleur nooit het enige signaal (pistebordjes hebben vorm en tekst).
- [ ] Contrast: tekst ≥ 4,5 : 1 (≥ 3 : 1 groot of vet), iconen ≥ 3 : 1. Test boven de felste kaart (gletsjer, veel sneeuw).
- [ ] Raakvlakken ≥ 44 × 44 pt.

**Sheet en chrome**
- [ ] Sheet: drie detents, kaart bedienbaar tot medium, ✕ via `Button(role: .close)`, dialogen aan hun knop.
- [ ] Scroll-randeffecten op `.automatic`, geen eigen verloop.

**Gelijkwaardigheid met de huidige app**
- [ ] Alle punten uit "Wat de app kan" (§2) werken, inclusief alle deep links en `-skikaartStart`.
- [ ] Bestaande gegevens (familie, skidagen, routevoorkeur) komen over: via een installatie over de oude app heen als dat kan, anders via export en import (§2).

---

## 11. Risico's en open vragen

**Risico's**

| Risico | Gevolg | Wat te doen |
|---|---|---|
| Geen lokale Swift-compiler | Trage terugkoppeling, compileerfouten pas in CI | Kleine commits; API's opzoeken in de documentatie; linter vóór elke push; CI-logs lezen met `gh api` |
| JavaScriptCore te traag of mist iets | Route of profiel traag, of de bundel draait niet | Meten in fase 1 en 5. Als het echt niet gaat: alleen dat ene stuk (bijvoorbeeld `routing.ts`) naar Swift porten, met de gouden tests als vangnet |
| Altijd-open systeemsheet gedraagt zich anders dan het eigen paneel (bijv. bij toetsenbord, of bij een tweede sheet) | Navigatie voelt raar | Proef in fase 3; een tweede sheet altijd vanuit de inhoud openen; fullScreenCover voor 3D |
| MapLibre Native-API anders dan hier beschreven | Compileerfouten | Officiële MapLibre iOS-documentatie volgen, niet dit plan of je geheugen |
| Teamwissel (gratis → betaald account): de nieuwe app kan niet over de oude heen | Familiecode, skidagen en offline gebieden weg | Export in de React Native-app en import in de SwiftUI-app (§2); offline gebieden opnieuw bewaren |
| Offline-database van MapLibre niet overgenomen na de overstap | Offline kaart moet opnieuw | Op de iPhone testen; anders in de app melden dat de gebruiker opnieuw moet bewaren |
| Geheimen voor tekenen lekken | Iemand kan builds uploaden onder het account | Alleen als GitHub-secrets; nooit in de repo, logs of chat; het `.p8`-bestand na de job verwijderen; geen TestFlight-upload vanuit pull requests |
| Xcode op de runner te oud voor iOS 27-API's | Build faalt | Xcode-versie vastzetten; iOS 27-API's achter gates zodat Xcode 26 ook werkt |

**Open vragen voor de eigenaar** (stel ze aan het begin van fase 0, en ga door met de standaard als er geen antwoord komt):
1. **Minimale iOS-versie 26.0?** Toestellen ouder dan de iPhone 11 vallen dan af. *Standaard: 26.0.*
2. **Donkere modus?** *Standaard: eerst alleen licht, zoals nu; donker later als losse stap.*
3. **Zoeken bovenin de sheet** (zoals Kaarten) in plaats van een zwevende balk bovenin? *Standaard: ja.*
4. **Mag de React Native-app weg** zodra de native app gelijkwaardig is (fase 11)? *Standaard: pas na expliciet akkoord.*
5. **Alleen TestFlight, of later de App Store?** *Standaard: alleen TestFlight.*
6. **Welke extra's uit fase 12, en in welke volgorde?** *Standaard: eerst de Live Activity voor Mijn skidag (alleen werk in deze repo), daarna push en universal links (die vragen ook werk in `Ski-app`).*
7. **Een eigen domein** voor de web-app (netter voor universal links dan `workers.dev`)? *Standaard: eerst testen met het huidige adres.*
8. **Exportknop in de huidige React Native-app** toevoegen (§2), zodat gegevens meekunnen naar de nieuwe app? *Standaard: ja, als eerste kleine stap.*

---

## 12. Werkafspraken

- **Branch:** werk op de branch die de sessie je geeft, nooit direct op `main`. Maak geen pull request tenzij de eigenaar erom vraagt.
- **Commits:** in het Nederlands, kort, zoals de bestaande geschiedenis (`git log --oneline`). Voeg `[skip ci]` alleen toe bij wijzigingen aan alleen documentatie.
- **`shared/` niet aanpassen.** Moet daar iets veranderen, dan in de web-app (`Ski-app`) en daarna opnieuw syncen. Wel mag je `scripts/sync-shared.mjs`
  aanpassen (bijvoorbeeld de bron van `WEB_BASE`).
- **`AGENTS.md`** gaat over de Expo-app. Volg het voor alles wat je in de React Native-code doet zolang die bestaat. Voor `apple/` geldt dit plan.
  Werk `AGENTS.md` bij in fase 11.
- **Bronnen gaan boven geheugen.** Apple: developer.apple.com/documentation en de HIG. MapLibre: de iOS-documentatie van MapLibre Native.
  De skill in `docs/liquid-glass/` citeert Apple waar hij een regel stelt.
- **Eerlijk rapporteren:** zeg wat in CI is getest en wat niet. Toestemming, achtergrondlocatie en meldingen kun je in de simulator maar deels testen.
  Vraag de eigenaar dat op de iPhone te controleren, met de TestFlight-build van die fase.
- **Geheimen:** vraag de eigenaar nooit om sleutels, wachtwoorden of `.p8`-inhoud in de chat. Leg uit welke GitHub-secret nodig is en laat de eigenaar die zelf toevoegen.

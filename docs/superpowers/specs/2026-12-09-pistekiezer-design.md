# Ontwerp: pistekiezer op de kaart

- **Datum:** 9 december 2026
- **Status:** spec goedgekeurd; uitvoeringsplan in [`../plans/2026-12-09-pistekiezer.md`](../plans/2026-12-09-pistekiezer.md)
- **Mockup:** [`2026-12-09-pistekiezer-mockup.html`](2026-12-09-pistekiezer-mockup.html) (voorbeelddata, open in een browser)

## 1. Aanleiding en doel

Inspiratie is een Instagram-reel (luca_radez, 30 november 2026) van een ski-app voor Cortina: een rustige kaart,
twee glazen pillen bovenin, een glazen label boven de gekozen piste, een carrousel van pistekaartjes onderin, en een
piste die bij het kiezen van boven naar beneden volkleurt. De 3D-afdaling uit de reel valt buiten deze opdracht.

**Doel:** pistes kiezen en vergelijken vanaf de kaart, zonder dat een sheet de halve kaart bedekt, in de stijl van de
reel. Alle bestaande functies blijven bereikbaar.

**Geslaagd als:**

1. Een tik op een piste op de kaart opent de pistekiezer: de kaart blijft vrij, de carrousel zweeft als glas onderin.
2. Vegen in de carrousel kiest de volgende piste; de kaart volgt en de piste kleurt bergaf vol.
3. Details zijn één tik of veeg verder, en omlaag vegen brengt je terug in de pistekiezer.
4. Zoeken, lijst, Vraag de berg, routeplanner, liften, plekken, skidag, familie, offline, lagen en delen werken zoals nu.
5. `npm run build:core`, `npm run typecheck`, `npm test` en `npm run lint:glass` (0 fouten, 0 waarschuwingen) slagen,
   net als de Swift-tests en XCUITests in CI.

## 2. Wat vast blijft

Uit [`docs/PLAN-swiftui-liquid-glass.md`](../../PLAN-swiftui-liquid-glass.md) en de bestaande app:

- Kaart over het hele scherm met één systeemsheet (hoogtes peek, medium, large); zoeken bovenin de sheet; de kaart is
  bedienbaar tot en met medium.
- Kleur is nooit het enige signaal: pistebordjes hebben vorm en tekst, de moeilijkheid staat er ook in woorden.
- Nooit glas op glas. Glas ligt op de kaart (inhoud); wat op de sheet ligt, gebruikt vulkleuren. Tekst op glas is `.primary`.
- Eén hoofdknop per scherm.
- `shared/` wordt niet aangepast; iOS-specifieke kaartlogica hoort in `apple/core/entry.ts`.
- Teksten in het Nederlands.

## 3. Gedrag

### 3.1 Standen op de kaarttab

| Stand | Wat je ziet |
|---|---|
| **A. Geen piste gekozen** | Zoals nu: de sheet met het gebiedsoverzicht, of zonder sheet alleen de gebiedspil (en weerpil, §4.1). |
| **B. Pistekiezer** (nieuw) | Geen sheet. Pillen bovenin, gekozen piste volgekleurd met label, carrousel onderin, ✕ boven de carrousel. |
| **C. Pistedetails** | Zoals nu: sheet op medium met `RunDetailView`. De vulling en startstip blijven op de kaart, het label niet. |

### 3.2 Overgangen

| Actie | Nu | Straks |
|---|---|---|
| Tik op een piste op de kaart (vanuit A of B) | C | B, met die piste in het midden |
| Veeg in de carrousel | – | Volgende of vorige piste; camera en vulling volgen |
| Tik op het middelste kaartje, of veeg omhoog op de carrousel | – | C voor die piste |
| Tik op een ander kaartje | – | Dat kaartje schuift naar het midden en wordt gekozen |
| Veeg de sheet omlaag in C, weg of naar de laagste stand (ongeacht hoe C geopend werd) | Sheet weg of laag | B, piste blijft gekozen |
| Terugknop in C | A | A (ongewijzigd) |
| ✕, tik op een lege plek op de kaart | Niets | Pistekiezer dicht; alleen de pillen blijven (A zonder sheet) |
| Tik op de gebiedspil in B | – | Pistekiezer dicht, gebiedsoverzicht in de sheet (A) |
| Tik op de weerpil in B | – | Weer in de sheet; sluit je die, dan terug in B |
| Een andere sheet opent vanuit B (lagen, weer) | – | Carrousel verborgen zolang die sheet open is, daarna terug in B |
| Piste kiezen via zoeken, lijst, Vraag de berg, Bewaard of route | C | C (ongewijzigd) |
| Tik op een lift of plek | Details | Ongewijzigd (een open pistekiezer sluit eerst) |
| Tik op een piste tijdens het kiezen van een routepunt | Genegeerd | Ongewijzigd |
| Tik op een piste in een buurgebied | Gebied wisselt, dan C | Gebied wisselt, dan B met de pistes van dat gebied |
| Ander gebied openen | – | Pistekiezer dicht |
| Andere tab en terug | – | Pistekiezer blijft zoals hij was |

### 3.3 Inhoud van de carrousel

- Dezelfde lijst en volgorde als het tabblad Pistes (`AppModel.filteredRuns`), dus met het actieve kleurfilter en het
  filter gereden / nog te doen.
- Valt de getikte piste buiten het filter, dan komt hij op zijn plek uit `runs` tussen de gefilterde pistes, en staat boven
  de carrousel een korte melding, bijvoorbeeld "Filter: alleen rood".
- Alleen pistes. Liften en plekken krijgen geen carrousel.

## 4. Wat je ziet

Zie de mockup. Nummers verwijzen naar de mockup.

### 4.1 Pillen bovenin (1, 2)

- Zichtbaar zolang er geen sheet open is (A zonder sheet en B). Met een open sheet toont de sheet zelf gebied en weer.
- **Gebiedspil:** bergicoon, gebiedsnaam, daaronder "n pistes" (`runs.count`), chevron omhoog. Tik opent het gebiedsoverzicht.
- **Weerpil:** symbool via `WeatherStore.symbolName(for:)`, afgeronde toptemperatuur ("−4°"), daaronder "top 2.750 m"
  (`summitElevation`). Tik opent het weer. Geen weergegevens: geen weerpil.
- Beide in de bestaande `GlassEffectContainer` linksboven, met `glassEffectID` en `.materialize`. Past het niet naast elkaar
  (smal scherm, grote tekst), dan staat de weerpil onder de gebiedspil (`ViewThatFits`).
- De kaartknoppen rechtsboven blijven ongewijzigd.

### 4.2 Label bij de start (3), alleen in B

- Glazen capsule: `PisteBadge`, naam (15 pt semibold), daaronder "{Moeilijkheid} · start op {hoogte}" (12 pt).
- Staat 48 pt boven de startstip, met een lijntje van 1,5 pt naar de stip.
- Blijft 12 pt van de schermranden en ontwijkt de kolom met kaartknoppen: overlapt het label die kolom in hoogte, dan
  schuift het naar links; het lijntje loopt dan schuin naar de stip.
- Zonder hoogteprofiel is het startpunt onbekend: dan geen label; het kaartje toont naam en moeilijkheid.
- Volgt de kaart bij schuiven en zoomen.
- `accessibilityHidden`: het kaartje geeft dezelfde informatie.

### 4.3 Vulling (4), in B en C

- De gekozen piste kleurt in ongeveer 1,5 s (ease-in-out) bergaf vol in zijn eigen kleur, met een witte rand
  (donkere modus: lichte halo). Een witte stip met donkere rand markeert de start; een kleinere stip loopt mee met de kop.
- De andere pistes dimmen naar ongeveer 30% dekking zolang er een piste gevuld is.
- Opnieuw afspelen bij elke nieuwe keuze en bij een tik op de al gekozen piste op de kaart.
- **Beperk beweging:** geen animatie, meteen vol.
- **Geen hoogteprofiel** (offline zonder bewaard gebied, laadfout) of een piste als vlak (`isArea`): geen vulling, wel de
  bestaande gloed (`run-selected-glow`).

### 4.4 Carrousel (5) en ✕ (6), alleen in B

- Kaartjes van 260 × 104 pt, hoek 24 pt, 10 pt tussenruimte; het middelste kaartje staat gecentreerd, de buren steken
  aan weerszijden uit. Eén kaartje per veeg.
- Inhoud: `PisteBadge` linksboven, moeilijkheid in hoofdletters rechtsboven (`run.difficultyLabel`), naam (18 pt semibold),
  daaronder "{lengte} · start {hoogte}". Zonder starthoogte alleen de lengte.
- Tijdens de vulling toont het middelste kaartje meelopend "{hoogte} HOOGTE · {afstand} AFSTAND", daarna weer de vaste tekst.
- Gekozen kaartje: glas getint met de pistekleur, rand in de pistekleur; de andere kaartjes iets kleiner en minder
  dekkend. Zwarte pistes krijgen in donkere modus een lichte rand, zodat ze zichtbaar blijven.
- Titel zonder naam: dezelfde regel als `RunDetailView` ("Piste {nummer}", anders het soort piste).
- De carrousel staat boven de tabbalk, en boven de skidagbalk tijdens het opnemen.
- ✕: glazen cirkel van 40 pt, rechts boven de carrousel, label "Sluit pistekiezer".
- Haptische tik bij elke nieuwe keuze.
- VoiceOver: de carrousel is één verstelbaar element (veeg omhoog of omlaag voor de volgende piste); dubbeltik opent de
  details. Label per piste: naam, moeilijkheid, lengte en starthoogte.

### 4.5 Kop van de pistedetails (7, 8), stand C

- Ondertitel: "{Moeilijkheid} · start op {hoogte}" (zonder hoogte: zoals nu, soort piste en gebied).
- De huidige drie kolommen (lengte, hoogteverschil, steilste stuk) worden drie tegels met een vulkleur (geen glas, ze
  liggen op de sheet).
- De rest van `RunDetailView` blijft gelijk.

### 4.6 Camera

- Bij elke keuze in B past de camera de piste in beeld (`runMeta`-bbox via `fitBounds`), met ruimte voor de pillen
  bovenin en de carrousel onderin (tabbalk + carrousel, plus de skidagbalk tijdens het opnemen).
- Beperk beweging: zonder animatie.

## 5. Techniek

### 5.1 Bestanden

| Bestand | Wijziging |
|---|---|
| `apple/core/entry.ts` | Bron `run-fill` (geojson) met lagen `run-fill-casing` en `run-fill` (lijn) en `run-fill-points` (startstip en kop) boven de pistelagen en onder de labels. Lijnkleur uit de eigenschap `color` van de feature. |
| `apple/core/golden.test.ts` | Controle dat de bron en de drie lagen in `fullNativeMapStyle` zitten, licht en donker. |
| `apple/Skikaart/Services/RunFillGeometry.swift` (nieuw) | Pure functie: profielreeks + voortgang → gevuld deel, stip aan de kop, hoogte en afgelegde afstand, en de GeoJSON daarvan. Houdt rekening met `breaks` (piste uit meerdere stukken). |
| `apple/Skikaart/Services/RunFillController.swift` (nieuw) | Speelt de vulling af op `CADisplayLink`, is af te breken en zet elk beeld rechtstreeks in de MapLibre-bron, buiten SwiftUI om. Hoogte en afstand gaan naar een klein `@Observable`-object voor het kaartje. |
| `apple/Skikaart/Services/RunProfileCache.swift` (nieuw) | Cache van hoogteprofielen per gebied; één berekening per piste; leeg bij gebiedswissel. |
| `apple/Skikaart/Map/RunEmphasis.swift` (nieuw) | Dekking van de pistelagen: kleurfilter en gekozen piste samen, de gekozen piste gaat voor. |
| `apple/Skikaart/State/RunPickerState.swift`, `apple/Skikaart/Theme/PisteFormat.swift` (nieuw) | Lijst van de carrousel en de teksten (titel, lengte, hoogte, ondertitels, VoiceOver). |
| `apple/Skikaart/State/AppModel+RunPicker.swift` (nieuw) | Alle overgangen uit §3.2. |
| `apple/Skikaart/State/AppModel.swift` | `handleMapPick(.run)` naar de pistekiezer; `onNavPathChanged` laat de selectie staan zolang de pistekiezer open is. |
| `apple/Skikaart/Map/SkiMapView.swift` | Ontvangt de vulling van `RunFillController`; dimt andere pistes via `RunEmphasis`; meldt de schermpositie van de startstip bij `regionIsChanging`/`regionDidChange` aan `RunPickerAnchor` (`@Observable`). |
| `apple/Skikaart/Views/RunPickerCarousel.swift` (nieuw) | Carrousel, kaartjes, filtermelding en ✕. |
| `apple/Skikaart/Views/RunPickerCallout.swift` (nieuw) | Label met lijntje en ontwijken van de kaartknoppen. |
| `apple/Skikaart/Views/MapScreen.swift`, `MapPillText.swift` (nieuw) | Pillen (§4.1), callout en carrousel als overlay; ondermarge voor de kaart in B; carrousel verbergen als een sheet open is; bij sluiten van de sheet terug naar B. |
| `apple/Skikaart/Views/RunDetailView.swift` | Profiel uit de cache; ondertitel en tegels (§4.5). |
| `apple/Skikaart/State/AppModel.swift` (deep links) | Startoptie `pistekiezer` (naast `gebied`, `zoek`, …) voor UI-tests en schermafdrukken. |
| `apple/SkikaartTests/…Tests.swift` (nieuw, per type hierboven), `apple/SkikaartUITests/SkikaartUITests.swift` | Zie §7. |

### 5.2 Toestand

```swift
struct RunPickerState: Equatable {
    var keys: [String]          // volgorde van de carrousel
    var selectedKey: String     // run.key van de gekozen piste
    var filterNotice: String?   // "Filter: alleen rood", alleen als de getikte piste erbuiten viel
}
// AppModel
var runPicker: RunPickerState?          // nil = pistekiezer dicht
let runProfiles: RunProfileCache        // per gebied, leeg bij gebiedswissel
```

`selectedKey` op de kaart (`selKey`) blijft de bron voor de gloed en het dimmen en wordt bij elke keuze bijgewerkt.

### 5.3 Verloop bij een keuze

1. `handleMapPick(.run)` → `openRunPicker`: lijst opbouwen (§3.3), sheet weg (`isMapSheetPresented = false`;
   `navPath` blijft staan), selectie zetten.
2. Camera naar de piste (§4.6).
3. Profiel uit de cache, of berekenen via `core.profileStatsForRun(runKey:downhill: true, …)` na het laden van de
   hoogtetegels (zoals `RunDetailView` nu doet). Daarna de profielen van de buurkaartjes op de achtergrond.
4. `RunFillController` speelt af; elk beeld gaat rechtstreeks naar de kaartbron, de meetellende waarden naar het kaartje.
5. Een nieuwe keuze breekt de lopende animatie en lopende berekeningen af (`Task`-annulering).

### 5.4 Keuzes

- **Groeiende lijn in plaats van een kleurverloop (`line-gradient`).** Werkt ook voor pistes uit meerdere stukken en
  loopt altijd bergaf, omdat het profiel al bergafwaarts staat. Risico: de kaartbron 30 tot 60 keer per seconde bijwerken.
  Stap 1 begint daarom met een proef. Hapert het, dan eerst 30 beelden per seconde; helpt dat niet, dan een kleurverloop
  voor pistes uit één stuk en meteen vol voor de rest.
- **Label als SwiftUI-overlay**, niet als annotatie van MapLibre: echt glas en ontwijken van de kaartknoppen. De
  positie komt uit een apart `@Observable`-object, zodat bij schuiven alleen het label opnieuw tekent.
- **Glas:** pillen en carrousel elk in een eigen `GlassEffectContainer`, `spacing` kleiner dan de tussenruimte, zodat
  kaartjes niet samensmelten. Tint alleen voor betekenis (gekozen piste). Verschijnen en verdwijnen met
  `glassEffectTransition(.materialize)`, nooit met `.opacity`.

## 6. Randgevallen

| Situatie | Gedrag |
|---|---|
| Piste buiten het actieve filter | Zie §3.3. |
| Piste zonder naam of nummer | Titel zoals in `RunDetailView`; bordje zonder nummer, wel vorm en kleur. |
| Piste als vlak (`isArea`) | Geen vulling, wel gloed. |
| Honderden pistes | `LazyHStack`; profielen alleen voor de gekozen piste en zijn buren. |
| Snel vegen | Animatie en berekening afbreken; alleen de laatste keuze speelt af. |
| Routepunt kiezen op de kaart | Geen pistekiezer. |
| Skidag wordt opgenomen | Carrousel boven de skidagbalk; ondermarge camera groeit mee. |
| Ander gebied openen | Pistekiezer dicht, profielcache leeg. |
| Weer niet beschikbaar | Geen weerpil. |
| Smal scherm of grote tekst | Weerpil onder de gebiedspil; kaartjes worden hoger, ondermarge camera groeit mee. |
| VoiceOver, Beperk beweging | Zie §4.2 tot en met §4.4. |
| Donkere modus | De bestaande verduistering onderaan de kaart loopt door achter de carrousel. |

## 7. Testen

- **Swift Testing**
  - `RunFillGeometry` en `RunFillController`: GeoJSON bij voortgang 0, 0,5 en 1; piste met `breaks`; hoogte en afstand
    bij tussenstanden; een nieuwe keuze wint van een lopende animatie.
  - `RunPickerState`: lijst, filtergeval met melding, één piste, buren. Teksten en de plaatsing van het label.
  - Profielcache: één berekening per piste, leeg na een gebiedswissel, ook als die midden in een berekening valt.
  - De overgangen in `AppModel` zelf toetst de XCUITest hieronder, omdat `AppModel` niet los in een unittest te maken is.
- **Vitest:** `run-fill` en de drie lagen staan in de kaartstijl (licht en donker).
- **XCUITest** via startoptie `pistekiezer`: carrousel zichtbaar, vegen verandert de gekozen piste, middelste kaartje
  opent de details (`run.routeButton`), omlaag vegen toont de carrousel weer, ✕ sluit hem. Bestaande tests blijven
  ongewijzigd: ze gaan via zoeken naar de details.
- **Schermafdrukken in CI:** pistekiezer erbij, licht en donker.
- **Vaste controles:** `build:core`, `typecheck`, `npm test`, `lint:glass` (0/0).
- **Niet automatisch te toetsen:** of de vulling vloeiend loopt. Na stap 1 een TestFlight-build (alleen na akkoord van
  de eigenaar) en beoordelen op de iPhone.

## 8. Stappen

Elke stap is los te testen en uit te brengen. Alles gebeurt op één branch (`feat/pistekiezer`), met een controlemoment
(CI, en na stap 1 een TestFlight-build na akkoord) na elke stap.

| Stap | Inhoud | Klaar als |
|---|---|---|
| **1. Vulling** | Proef groeiende lijn; `run-fill` in de kaartstijl; `RunFillGeometry` en `RunFillController`; dimmen; profielcache (ook in `RunDetailView`). Zichtbaar in C voor elke manier van kiezen. | Tests uit §7 voor animator en cache groen; vulling loopt vloeiend op de iPhone. |
| **2. Pistekiezer** | `RunPickerState` en overgangen; carrousel; label; ✕; kaarttik naar B; sheet omlaag naar B; camera-marges; startoptie en UI-test. | Alle overgangen uit §3.2 werken; UI-test en unittests groen. |
| **3. Pillen** | Gebiedspil met aantal pistes, weerpil, schikken op smalle schermen. | Schermafdrukken licht en donker kloppen met de mockup. |
| **4. Detailkop** | Starthoogte in de ondertitel, drie tegels. | Bestaande detail-tests groen; schermafdrukken kloppen. |

`MARKETING_VERSION` in `apple/project.yml` gaat omhoog bij elke stap die uitkomt (nu 2.6.0, de App Store-versie).

## 9. Buiten deze opdracht

- De 3D-afdaling, de minikaart met voortgang en de hoogte/afstand-balk tijdens het rijden uit de reel.
- Het overzichtskaartje "run complete" uit de reel.
- Andere schermen restylen, zoals de skidag-replay.

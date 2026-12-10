# Pistekiezer op de kaart — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pistes kiezen vanaf de kaart met een zwevende glazen carrousel, een label bij de start en een piste die bergaf volkleurt, zonder bestaande functies kwijt te raken.

**Architecture:** De vulling is een eigen kaartlaag (`run-fill`) die een `RunFillController` per beeld direct in MapLibre zet, buiten SwiftUI om; alleen een klein `@Observable`-object met hoogte/afstand ververst de kaartjes. De pistekiezer is een toestand in `AppModel` (`RunPickerState`) met overlays in `MapScreen`. Pure logica (geometrie, plaatsing, teksten, carrousel-lijst) staat in losse typen met Swift Testing-tests.

**Tech Stack:** SwiftUI (iOS 26, Liquid Glass), MapLibre Native iOS, SkiCore (TypeScript → JavaScriptCore), Swift Testing, XCUITest, Vitest, GitHub Actions (macOS-runner).

**Spec:** [`docs/superpowers/specs/2026-12-09-pistekiezer-design.md`](../specs/2026-12-09-pistekiezer-design.md), mockup [`2026-12-09-pistekiezer-mockup.html`](../specs/2026-12-09-pistekiezer-mockup.html).

## Global Constraints

- iOS 26.0+, Swift 6 met strikte concurrency; native Liquid Glass volgens `docs/liquid-glass/SKILL.md`. `npm run lint:glass` eindigt met 0 errors en 0 warnings (werkt `python3` lokaal niet: `python docs/liquid-glass/scripts/check_glass.py apple --target 26.0 --strict`).
- Nooit glas op glas: glas alleen op de kaart (pillen, label, carrousel, ✕); op de sheet vulkleuren. Tekst op glas `.primary`. Glas verschijnt/verdwijnt met `glassEffectTransition(.materialize)`, nooit via `.opacity`.
- Kleur is nooit het enige signaal: altijd `PisteBadge` (vorm) plus moeilijkheid in woorden (`run.difficultyLabel`).
- `shared/` niet aanpassen; kaartstijl-wijzigingen in `apple/core/entry.ts`. `apple/Skikaart.xcodeproj` en `SkiCore.js` blijven buiten Git.
- Alle gebruikerstekst Nederlands; getallen in `nl_NL`: "2,1 km", "2.620 m", "612 m".
- Werkbranch `feat/pistekiezer`. Geen push, PR, CI-run of TestFlight zonder akkoord van de eigenaar. Geen PR zonder expliciete vraag.
- Lokaal (Windows) draaien: `npm run build:core`, `npm run typecheck`, `npm test`, `npm run lint:glass`. Swift-tests en XCUITests draaien alleen in CI: `gh workflow run ios.yml --ref feat/pistekiezer`, daarna `gh run list --workflow ios.yml --branch feat/pistekiezer --limit 1` en `gh run view <id>`. Eén CI-run per stap (een run duurt ±30 min); controleer in de log dat de nieuwe tests zijn uitgevoerd en geslaagd.
- Testgebied voor UI-tests en schermafdrukken: Ischgl `7c2f2690d339`, piste `26`.
- Vaste waarden uit de spec: vulduur 1,5 s ease-in-out; andere pistes ±30% dekking; label 48 pt boven de startstip, 12 pt van schermranden, lijntje 1,5 pt; kaartjes 260 × 104 pt, hoek 24 pt, tussenruimte 10 pt; ✕ 40 pt.
- `MARKETING_VERSION` (`apple/project.yml`, nu `2.6.0`) gaat pas omhoog als de eigenaar een stap uitbrengt: eerst `2.7.0`.

## Review Focus

1. **Snel vegen of tikken:** een lopende animatie of een laat binnenkomend hoogteprofiel van de vorige piste overschrijft nooit de nieuwe keuze. → Task 4 (`latestPlayWins`), Task 7 stap 3.
2. **Gebiedswissel terwijl een profiel laadt:** het resultaat van het oude gebied komt niet in de cache van het nieuwe. → Task 4 (`resetDuringLoadDiscards`).
3. **Startpunt rechtsboven of aan de schermrand:** het label blijft helemaal in beeld en vrij van de kaartknoppen. → Task 8.
4. **Piste zonder hoogteprofiel of als vlak:** geen vulling, wel gloed. Het kaartje toont geen "start". Er is geen label, want het startpunt is onbekend. → Task 6 (teksten), Task 4 stap 3, Task 8 stap 2.
5. **Gebied met één piste, of een filter dat de getikte piste uitsluit en verder niets overlaat:** carrousel met alleen die piste, vegen doet niets, geen lege lijst. → Task 6.

---

## Stap 1 — Vulling

### Task 1: Vullaag in de kaartstijl

**Files:**
- Modify: `apple/core/entry.ts` (bronnen rond regel 392, lagen na `skied-runs-glow` rond regel 432)
- Test: `apple/core/golden.test.ts`

**Interfaces:**
- Produces: bron `run-fill` (geojson, leeg) en lagen `run-fill-casing`, `run-fill` (type `line`, filter LineString) en `run-fill-points` (type `circle`, filter Point), direct vóór `run-labels`. Features verwachten eigenschappen `color` (hex) en, voor punten, `role` = `"start"` of `"head"`.

- [ ] **Step 1: Write the failing test** in de bestaande `describe` van `golden.test.ts`:

```ts
it("native stijl bevat de vullaag van de pistekiezer onder de pistenamen", () => {
  for (const dark of [false, true]) {
    const style = JSON.parse(core.fullNativeMapStyle("e", dark));
    expect(style.sources["run-fill"].type).toBe("geojson");
    const ids = style.layers.map((l: { id: string }) => l.id);
    const at = (id: string) => ids.indexOf(id);
    expect(at("run-fill-casing")).toBeGreaterThan(at("run-casing"));
    expect(at("run-fill")).toBe(at("run-fill-casing") + 1);
    expect(at("run-fill-points")).toBe(at("run-fill") + 1);
    expect(at("run-fill-points")).toBeLessThan(at("run-labels"));
    const fill = style.layers[at("run-fill")];
    expect(fill.paint["line-color"]).toEqual(["get", "color"]);
    expect(style.layers[at("run-fill-points")].paint["circle-radius"]).toEqual(["match", ["get", "role"], "start", 6, 4.5]);
  }
});
```

- [ ] **Step 2: Run test to verify it fails** — `npm run build:core && npm test` → FAIL (`run-fill` ontbreekt).

- [ ] **Step 3: Implement in `fullNativeMapStyle`**: `sources["run-fill"] = { type: "geojson", data: EMPTY_FC }`; de drie lagen met `splice` vóór de index van `run-labels` in `mergedLayers` (anders `push`). Waarden: casing `line-color` licht `#ffffff` / donker `rgba(255,255,255,0.6)`, `line-width` `["interpolate",["linear"],["zoom"],12,8,16,14]`; fill `line-width` `["interpolate",["linear"],["zoom"],12,5,16,9]`; beide `line-cap`/`line-join` `round`; punten `circle-color` `#ffffff`, `circle-stroke-color` licht `#12263c` / donker `#090f17`, `circle-stroke-width` 2.5.

- [ ] **Step 4: Run** `npm run build:core && npm run typecheck && npm test` → PASS.

- [ ] **Step 5: Commit** — `git add apple/core/entry.ts apple/core/golden.test.ts && git commit -m "feat(kaart): vullaag run-fill voor de pistekiezer"`

### Task 2: Geometrie van de vulling

**Files:**
- Create: `apple/Skikaart/Services/RunFillGeometry.swift`
- Test: `apple/SkikaartTests/RunFillGeometryTests.swift`

**Interfaces:**
- Consumes: `ProfileSeries` (`points: [[Double]]` als [lon, lat], `distances` cumulatief over alle stukken, `heights`, `breaks` = startindexen van volgende stukken).
- Produces:

```swift
public struct RunFillFrame: Equatable, Sendable {
    public let lines: [[[Double]]]   // gevulde stukken, elk ≥ 2 punten
    public let start: [Double]       // series.points[0]
    public let head: [Double]?       // nil bij voortgang 0 of 1
    public let altitude: Double      // hoogte bij de kop (m)
    public let distance: Double      // afgelegde afstand (m)
}
public enum RunFillGeometry {
    public static func frame(series: ProfileSeries, progress: Double) -> RunFillFrame?  // nil bij < 2 punten
    public static func geoJSON(_ frame: RunFillFrame, colorHex: String) -> String
    public static let emptyGeoJSON: String   // gelijk aan MapSourcesSnapshot.emptyGeoJSON
    public static func easeInOut(_ t: Double) -> Double  // t<0.5: 2t², anders 1-(-2t+2)²/2
}
```

- [ ] **Step 1: Write the failing tests** (`@Suite struct RunFillGeometryTests`), met reeks A: punten `[[0,0],[0,1],[0,2],[0,3]]`, afstanden `[0,100,200,300]`, hoogtes `[2000,1900,1800,1700]`, `breaks: []`; reeks B (twee stukken): punten `[[0,0],[0,1],[5,0],[5,1]]`, afstanden `[0,100,100,200]`, hoogtes `[2000,1900,1850,1750]`, `breaks: [2]`.
  - `progressZero`: `lines == []`, `head == nil`, `altitude == 2000`, `distance == 0`, `start == [0,0]`.
  - `progressHalf`: `lines == [[[0,0],[0,1],[0,1.5]]]`, `head == [0,1.5]`, `altitude == 1850`, `distance == 150`.
  - `progressFull`: `lines == [A.points]`, `head == nil`, `altitude == 1700`, `distance == 300`.
  - `clampsProgress`: `frame(A, -1) == frame(A, 0)` en `frame(A, 2) == frame(A, 1)`.
  - `multiSegment`: `frame(B, 0.75)!.lines == [[[0,0],[0,1]], [[5,0],[5,0.5]]]`, `altitude == 1800`.
  - `tooFewPoints`: reeks met één punt → `nil`.
  - `geoJSONFeatures`: decodeer `geoJSON(frame(A,0.5)!, colorHex: "#d8363b")` met `JSONSerialization`; 1 LineString met `color == "#d8363b"`, Points met `role` `"start"` en `"head"`. Bij voortgang 1 geen `head`.
  - `easing`: `easeInOut(0) == 0`, `easeInOut(0.5) == 0.5`, `easeInOut(1) == 1`, `easeInOut(0.25) == 0.125`.

- [ ] **Step 2: Implement** — doelafstand `D = clamp(progress) × distances.last`; per stuk (uit `breaks`) de punten met afstand ≤ D plus een lineair geïnterpoleerd punt op D; hoogte idem geïnterpoleerd.

- [ ] **Step 3: Commit** — `git commit -m "feat(vulling): geometrie van de bergaf vullende piste"` (Swift-tests draaien in de CI-run van Task 5).

### Task 3: Andere pistes dimmen

**Files:**
- Create: `apple/Skikaart/Map/RunEmphasis.swift`
- Modify: `apple/Skikaart/Map/SkiMapView.swift` (param `colorFilterHex` → `runEmphasis`; `applyColorFilterIfNeeded` → `applyRunEmphasisIfNeeded`, regels 413-443)
- Modify: `apple/Skikaart/Views/MapScreen.swift` (doorgeven)
- Test: `apple/SkikaartTests/RunEmphasisTests.swift`

**Interfaces:**
- Produces:

```swift
public struct RunEmphasis: Equatable, Sendable {
    public var colorHex: String?
    public var focusSelKey: String?   // gaat vóór colorHex
    public init(colorHex: String? = nil, focusSelKey: String? = nil)
    /// JSON-object voor NSExpression(mglJSONObject:), of een Double als er niets te benadrukken valt.
    public func opacityExpression(active: Double, dim: Double, focusDim: Double, normal: Double) -> Any
}
```

- [ ] **Step 1: Write the failing tests**:
  - `noneIsConstant`: `RunEmphasis().opacityExpression(active:1, dim:0.16, focusDim:0.3, normal:0.9) as? Double == 0.9`.
  - `colorFilter`: met `colorHex: "#d8363b"` → `as? NSArray == ["case", ["==", ["get","color"], "#d8363b"], 1.0, 0.16] as NSArray`.
  - `focusWinsOverColor`: met beide gezet en `focusSelKey: "a|26"` → `["case", ["==", ["get","selKey"], "a|26"], 1.0, 0.3]`.

- [ ] **Step 2: Implement** en gebruik in de coördinator met per laag `focusDim`: `run-lines` 0.3, `run-lines-dashed` 0.3, `run-lines-tour` 0.25, `run-areas` 0.05, `run-casing` 0.3, `run-labels` 0.35 (overige waarden ongewijzigd). `MapScreen` geeft `RunEmphasis(colorHex: model.colorFilterHex, focusSelKey: model.runFillFocusSelKey)` door (`runFillFocusSelKey` komt uit Task 4; tot dan `nil`).

- [ ] **Step 3: Commit** — `git commit -m "feat(kaart): andere pistes dimmen rond de gekozen piste"`

### Task 4: Vulling afspelen, profielcache en detailscherm

**Files:**
- Create: `apple/Skikaart/Services/RunFillController.swift`
- Create: `apple/Skikaart/Services/RunProfileCache.swift`
- Modify: `apple/Skikaart/Map/SkiMapView.swift` (coördinator implementeert `RunFillSink`; nieuwe param `runFill: RunFillController`; laatste JSON opnieuw zetten na `handleStyleLoaded`)
- Modify: `apple/Skikaart/State/AppModel.swift` (eigenschappen + `loadRunProfile`, `playRunFill`, `clearRunFill`; `openArea` reset cache en vulling; `onNavPathChanged` wist de vulling als er geen run meer in het pad staat en de pistekiezer dicht is)
- Modify: `apple/Skikaart/Views/RunDetailView.swift` (profiel via `model.loadRunProfile`, vulling via `model.playRunFill`)
- Test: `apple/SkikaartTests/RunFillControllerTests.swift`, `apple/SkikaartTests/RunProfileCacheTests.swift`

**Interfaces:**
- Consumes: `RunFillGeometry` (Task 2), `RunEmphasis` (Task 3).
- Produces:

```swift
@MainActor public protocol RunFillSink: AnyObject { func showRunFill(geoJSON: String) }
@MainActor public protocol RunFillFrameDriver: AnyObject {
    func start(_ tick: @escaping @MainActor (CFTimeInterval) -> Void)
    func stop()
}
@MainActor public final class DisplayLinkDriver: RunFillFrameDriver   // CADisplayLink, preferredFrameRateRange 30...60
@MainActor @Observable public final class RunFillProgress {
    public internal(set) var isPlaying: Bool
    public internal(set) var altitude: Double?
    public internal(set) var distance: Double?
}
@MainActor public final class RunFillController {
    public static let duration: CFTimeInterval = 1.5
    public weak var sink: RunFillSink?
    public let progress: RunFillProgress
    public private(set) var currentKey: String?
    public init(driver: RunFillFrameDriver = DisplayLinkDriver())
    public func play(key: String, series: ProfileSeries, colorHex: String, animated: Bool)
    public func clear()
}
@MainActor public final class RunProfileCache {
    public private(set) var areaId: String?
    public init()
    public func reset(areaId: String?)
    public func cached(_ runKey: String) -> ProfileStats?
    public func profile(runKey: String, areaId: String,
                        load: @escaping @MainActor () async -> ProfileStats?) async -> ProfileStats?
}
// AppModel (opgeslagen eigenschappen in AppModel.swift)
public let runFill = RunFillController()
public let runProfiles = RunProfileCache()
public private(set) var runFillFocusSelKey: String?
public private(set) var runFillStart: [Double]?          // [lon, lat] van de startstip
public func loadRunProfile(_ run: RunSummary) async -> ProfileStats?
public func playRunFill(for run: RunSummary, animated: Bool) async
public func clearRunFill()
```

- [ ] **Step 1: Write the failing tests** met een `ManualDriver` (houdt de tick-closure vast, `func fire(_ t: CFTimeInterval)`, telt `stop()`) en een `RecordingSink` (bewaart alle JSON):
  - `instantPlayShowsFullFill`: `play(animated: false)` → sink kreeg één JSON zonder `"head"`, `progress.isPlaying == false`, `progress.altitude == 1700` (reeks A uit Task 2).
  - `animatedPlayAdvances`: `play(animated: true)`; `fire(0)`, `fire(0.75)` → laatste JSON bevat `"head"` en `isPlaying == true`; `fire(1.5)` → geen `"head"`, `isPlaying == false`, driver gestopt.
  - `latestPlayWins`: play key `"a"` kleur `#2f6fd9`, `fire(0)`, play key `"b"` kleur `#d8363b`, `fire(10)`, `fire(11.5)` → laatste JSON bevat `#d8363b` en niet `#2f6fd9`; `currentKey == "b"`.
  - `clearEmpties`: na `clear()` is de laatste JSON `RunFillGeometry.emptyGeoJSON`, `currentKey == nil`.
  - `loadsOnce`: twee gelijktijdige `profile(runKey: "26", areaId: "x")` → loader 1× aangeroepen, beide krijgen dezelfde stats; daarna `cached("26") != nil`.
  - `resetDuringLoadDiscards`: start load voor gebied `"x"`, roep tijdens het laden `reset(areaId: "y")` aan, laat de load afmaken → `cached("26") == nil`.

- [ ] **Step 2: Implement** de controller (eerste tick = t0; `e = easeInOut(min(1,(t−t0)/duration))`; bij `e == 1` driver stoppen) en de cache (lopende loads per sleutel als `Task`; resultaat alleen bewaren als `areaId` nog gelijk is).

- [ ] **Step 3: Wire up `AppModel`**:
  - `loadRunProfile` gebruikt de bestaande DEM-aanpak uit `RunDetailView.loadRunData` (`core.runMeta` bbox, anders `activeArea.b`, `dem.preloadTiles`, `core.profileStatsForRun(runKey:downhill: true, elevation:)`), via `runProfiles.profile`.
  - `playRunFill` bewaart `run.key` als lopend verzoek. Na het laden alleen doorgaan als dat verzoek nog het laatste is. Geen profiel of `run.props.isArea` → `clearRunFill()` (gloed blijft via `selectedKey`). Anders `runFillFocusSelKey = run.props.selKey ?? "\(areaId)|\(run.key)"`, `runFillStart = series.points.first` en `runFill.play(key:series:colorHex: run.colorHex, animated:)`.
  - `clearRunFill` zet beide op `nil` en roept `runFill.clear()` aan.
  - `openArea` roept `runProfiles.reset(areaId:)` en `clearRunFill()` aan.

- [ ] **Step 4: Wire up `RunDetailView`** — de stats komen uit `model.loadRunProfile(run)`. Daarna, alleen als `model.runFill.currentKey != run.key` (komt C uit B, dan staat de vulling er al), `await model.playRunFill(for: run, animated: !reduceMotion)` met `@Environment(\.accessibilityReduceMotion)`. Steile stukken, startpunt en deellink blijven zoals ze zijn.

- [ ] **Step 5: Run lokaal** `npm run build:core && npm run typecheck && npm test && npm run lint:glass` → PASS.

- [ ] **Step 6: Commit** — `git commit -m "feat(vulling): vulling afspelen, profielcache en detailscherm"`

### Task 5: Controlemoment stap 1

- [ ] **Step 1:** Vraag de eigenaar om akkoord voor push en CI-run. Daarna: `git push -u origin feat/pistekiezer` en `gh workflow run ios.yml --ref feat/pistekiezer`.
- [ ] **Step 2:** Controleer de run met `gh run view <id> --log` en zoek op `RunFillGeometryTests`, `RunEmphasisTests`, `RunFillControllerTests` en `RunProfileCacheTests`: allemaal geslaagd, `** TEST SUCCEEDED **`, XCUITests groen.
- [ ] **Step 3:** Vraag de eigenaar of er een TestFlight-build mag komen (`native-testflight.yml`, versie `2.7.0`) en of hij de vulling op de iPhone wil beoordelen (piste openen via zoeken).
- [ ] **Step 4:** Hapert de vulling, zet dan in `DisplayLinkDriver` `preferredFrameRateRange` op 30...30 en beoordeel opnieuw. Hapert hij nog steeds, stop dan en leg de eigenaar het kleurverloop als alternatief voor (spec §5.4). Dat krijgt een eigen mini-plan.

---

## Stap 2 — Pistekiezer

### Task 6: Toestand en teksten van de pistekiezer

**Files:**
- Create: `apple/Skikaart/State/RunPickerState.swift`
- Create: `apple/Skikaart/Theme/PisteFormat.swift`
- Test: `apple/SkikaartTests/RunPickerStateTests.swift`, `apple/SkikaartTests/PisteFormatTests.swift`

**Interfaces:**
- Produces:

```swift
public struct RunPickerState: Equatable, Sendable {
    public private(set) var keys: [String]
    public private(set) var selectedKey: String
    public let filterNotice: String?
    public static func make(tapped: String, filtered: [String], all: [String], filterNotice: String?) -> RunPickerState
    @discardableResult public mutating func select(_ key: String) -> Bool   // false als key ontbreekt
    public var selectedIndex: Int { get }
    public func neighbors(of key: String) -> [String]                       // vorige en volgende, voor zover aanwezig
    public static func filterNotice(colorLabel: String?, skied: SkiedRunFilter) -> String?
}
public enum PisteFormat {
    public static func title(name: String, ref: String, kindLabel: String) -> String  // naam, anders "Piste {ref}", anders kindLabel
    public static func length(_ meters: Double) -> String        // < 1000: "612 m", anders "2,1 km"
    public static func altitude(_ meters: Double) -> String      // "2.620 m"
    public static func cardSubtitle(lengthM: Double, startAltitude: Double?) -> String
    public static func startLine(difficulty: String, startAltitude: Double?) -> String
    public static func cardAccessibility(name: String, difficulty: String, lengthM: Double, startAltitude: Double?) -> String
}
extension RunSummary { public var displayTitle: String }   // PisteFormat.title(name: props.name, ref: props.ref, kindLabel: kindLabel)
```

- [ ] **Step 1: Write the failing tests**:
  - `tappedInsideFilter`: `make(tapped:"b", filtered:["a","b","c"], all:["a","x","b","c"], filterNotice:"Filter: alleen rood")` → `keys == ["a","b","c"]`, `selectedKey == "b"`, `filterNotice == nil`.
  - `tappedOutsideFilterKeepsOrder`: `make(tapped:"x", filtered:["a","c"], all:["a","x","b","c"], filterNotice:"Filter: alleen rood")` → `keys == ["a","x","c"]`, `filterNotice == "Filter: alleen rood"`.
  - `filterLeavesNothing`: `make(tapped:"x", filtered:[], all:["a","x"], filterNotice:"Filter: nog te doen")` → `keys == ["x"]`.
  - `singleRun`: `keys == ["x"]` → `neighbors(of:"x") == []`, `select("y") == false`, `selectedKey == "x"`.
  - `neighbors`: `["a","b","c"]` → `neighbors(of:"b") == ["a","c"]`, `neighbors(of:"a") == ["b"]`.
  - `filterNoticeTexts`: `("Rood", .all)` → `"Filter: alleen rood"`; `(nil, .skied)` → `"Filter: alleen geskied"`; `(nil, .todo)` → `"Filter: nog te doen"`; `("Rood", .todo)` → `"Filter: alleen rood · nog te doen"`; `(nil, .all)` → `nil`.
  - `titles`: `title(name:"Höllenkar", ref:"26", kindLabel:"Afdaling") == "Höllenkar"`, `title(name:"", ref:"26", kindLabel:"Afdaling") == "Piste 26"`, `title(name:"", ref:"", kindLabel:"Afdaling") == "Afdaling"`.
  - `formatting`: `length(612) == "612 m"`, `length(2100) == "2,1 km"`, `altitude(2620.4) == "2.620 m"`, `cardSubtitle(lengthM:2100, startAltitude:2620) == "2,1 km · start 2.620 m"`, `cardSubtitle(lengthM:1400, startAltitude:nil) == "1,4 km"`, `startLine(difficulty:"Rood", startAltitude:2620) == "Rood · start op 2.620 m"`, `startLine(difficulty:"Rood", startAltitude:nil) == "Rood"`, `cardAccessibility(name:"Höllenkar", difficulty:"Rood", lengthM:2100, startAltitude:2620) == "Höllenkar, Rood, 2,1 km, start op 2.620 m"`.

- [ ] **Step 2: Implement** (formatter met `Locale(identifier: "nl_NL")`, groepering aan, km met precies 1 decimaal).

- [ ] **Step 3: Commit** — `git commit -m "feat(pistekiezer): toestand, filtermelding en teksten"`

### Task 7: Overgangen in AppModel

**Files:**
- Create: `apple/Skikaart/State/AppModel+RunPicker.swift`
- Modify: `apple/Skikaart/State/AppModel.swift`: opgeslagen `public var runPicker: RunPickerState?`; `handleMapPick` (regel 2242); `onNavPathChanged` (regel 2221); `openArea`; deep link `gebied/<id>/pistekiezer/<sleutel>` naast `piste` (regel 2364).

**Interfaces:**
- Consumes: `RunPickerState`, `RunSummary.displayTitle`, `playRunFill`, `clearRunFill`, `loadRunProfile`, `runFill.currentKey`.
- Produces (in de extensie):

```swift
public func openRunPicker(_ run: RunSummary, replayFill: Bool)  // kaarttik en deep link: true; terug uit details: false
public func selectInRunPicker(_ key: String)
public func closeRunPicker()
public func openRunDetailsFromPicker()                // navPath = [.run(key:)], sheetDetent = .medium, sheet open
public func openAreaOverviewFromPill()                // pistekiezer open: closeRunPicker + navPath = []; daarna zoals de huidige pil: sheetDetent = .medium, isMapSheetPresented = true
public func mapSheetSwipedAway()                      // alleen door de sheet-binding aangeroepen
public func userChangedSheetDetent(_ detent: PresentationDetent)  // alleen door de detent-binding aangeroepen
public var isRunPickerVisible: Bool { get }           // runPicker != nil && activeMapSheet == nil
```

- [ ] **Step 1: `openRunPicker`** — staat de piste al in `runPicker`, dan alleen `select`. Anders `RunPickerState.make` met `filteredRuns`/`runs` als sleutels en `filterNotice(colorLabel:skied:)`. De kleurnaam komt uit `activeComposition.first { $0.color == colorFilterHex }?.label`. Daarna, in beide gevallen:
  - `isSearchActive = false`, `selectedKey` = selKey zoals in `selectRun`, `selectedTab = .map`, `isMapSheetPresented = false`. `navPath` blijft ongemoeid.
  - Camera: `fitBounds` op de `runMeta`-bbox, zonder animatie als `UIAccessibility.isReduceMotionEnabled`.
  - Als `replayFill || runFill.currentKey != run.key`: `Task { await playRunFill(for: run, animated: !UIAccessibility.isReduceMotionEnabled) }`.
  - Op de achtergrond `loadRunProfile` voor `neighbors`.
- [ ] **Step 2: `selectInRunPicker`** doet hetzelfde als stap 1 met `replayFill: true`, maar alleen voor een sleutel uit `runPicker.keys`. **`closeRunPicker`** zet `runPicker = nil`, breekt de prefetch af en roept `clearRunFill()` en `clearProfileCursor()` aan. Het zet `selectedKey = nil` en, als de sheet verborgen is, `navPath = []`, zodat de gebiedspil daarna het overzicht opent en geen oude details.
- [ ] **Step 3: Vervangen keuzes** — `playRunFill` speelt alleen af als `run.key` nog het laatste verzoek is (Task 4). Een nieuwe keuze breekt de lopende prefetch-taken af.
- [ ] **Step 3b: `handleMapPick`** — de bestaande regel `if routeDraft.mapPickActive { return }` blijft bovenaan staan. `.run` roept in beide takken `openRunPicker(match, replayFill: true)` aan in plaats van `selectRun`. Bij de tak voor een ander gebied gebeurt dat na `activeLoadTask`. `.lift` en `.poi` roepen eerst `closeRunPicker()` aan als de pistekiezer open is, daarna gaat het zoals nu. **Deep link** `gebied/<id>/pistekiezer/<sleutel>` gebruikt dezelfde opbouw als `piste`, maar eindigt met `openRunPicker(match, replayFill: true)`.
- [ ] **Step 4: `onNavPathChanged`** — de selectie en vulling worden alleen gewist als `runPicker == nil`. Is `navPath` leeg terwijl de sheet zichtbaar is en `runPicker != nil` (terugknop in de details), dan `closeRunPicker()`.
- [ ] **Step 5: Sheetovergangen** — eindigt `navPath` op `.run(key)`, dan opent `mapSheetSwipedAway` de pistekiezer voor die piste (`replayFill: false`). Anders zet het alleen `activeMapSheet = nil`, en blijft een bestaande `runPicker` staan (zo kom je na het weer terug in B). Geeft `userChangedSheetDetent` `.height(152)` terwijl `navPath` op `.run(key)` eindigt, dan opent ook de pistekiezer. Zo brengt één veeg omlaag uit de details je in B (spec §3.2). Anders zet het alleen `sheetDetent`.
- [ ] **Step 6: `openArea`** sluit de pistekiezer. Programmatische sluitingen van de sheet (`isMapSheetPresented = false` elders) roepen deze functies nooit aan.
- [ ] **Step 7: Run lokaal** de npm-controles → PASS. **Commit** — `git commit -m "feat(pistekiezer): overgangen tussen kaart, pistekiezer en details"`

### Task 8: Label bij de start

**Files:**
- Create: `apple/Skikaart/Views/RunPickerCallout.swift` (view + `RunCalloutPlacement`)
- Create: `apple/Skikaart/Map/RunPickerAnchor.swift`
- Modify: `apple/Skikaart/Map/SkiMapView.swift` (params `anchor: RunPickerAnchor`, `anchorCoordinate: [Double]?`; projecteren in `mapViewRegionIsChanging(_:)`, `regionDidChangeAnimated` en wanneer de coördinaat wijzigt)
- Modify: `apple/Skikaart/State/AppModel.swift` (`public let runPickerAnchor = RunPickerAnchor()`)
- Test: `apple/SkikaartTests/RunCalloutPlacementTests.swift`

**Interfaces:**
- Consumes: `model.runFillStart`, `PisteFormat.startLine`.
- Produces:

```swift
@MainActor @Observable public final class RunPickerAnchor { public var startPoint: CGPoint? }
public enum RunCalloutPlacement {
    public static let gap: CGFloat = 48
    public static let edge: CGFloat = 12
    public static let avoidMargin: CGFloat = 10
    public static func origin(start: CGPoint, size: CGSize, screen: CGSize, avoid: CGRect) -> CGPoint
    public static func leaderTop(start: CGPoint, origin: CGPoint, size: CGSize) -> CGPoint  // x geklemd binnen [origin.x+18, origin.x+w−18], y = origin.y+h
}
struct RunPickerCallout: View   // run: RunSummary, startAltitude: Double?, anchor: RunPickerAnchor, avoid: CGRect
```

- [ ] **Step 1: Write the failing tests** (scherm 390 × 844, label 190 × 46, avoid `CGRect(x: 334, y: 56, width: 44, height: 204)`):
  - `centeredAboveStart`: start (172, 222) → origin (77, 128).
  - `clampedLeft`: start (20, 400) → origin.x == 12.
  - `clampedRight`: start (385, 500) → origin.x == 390 − 12 − 190.
  - `avoidsControls`: start (330, 262) → het labelkader snijdt `avoid` niet en origin.x + 190 ≤ 334 − 10.
  - `leaderClamped`: `leaderTop(start: (330,262), origin: (100,168), size: (190,46)) == (272, 214)`.

- [ ] **Step 2: Implement** de plaatsing en de view. Het label verschijnt alleen als `model.runFillStart` en `anchor.startPoint` bekend zijn. Zonder hoogteprofiel is er dus geen label (Review Focus 4). De view toont een glazen capsule (`.glassEffect(.regular, in: .capsule)`) met `PisteBadge`, `displayTitle` (15 pt semibold) en `startLine` (12 pt). Het lijntje is een `Path` van 1,5 pt in `.primary` met dekking 0.6. `accessibilityHidden(true)`. Overlay en kaart gebruiken dezelfde coördinatenruimte (`.ignoresSafeArea()`).
- [ ] **Step 3: Commit** — `git commit -m "feat(pistekiezer): label met lijntje naar de start"`

### Task 9: Carrousel, ✕ en integratie in MapScreen

**Files:**
- Create: `apple/Skikaart/Views/RunPickerCarousel.swift`
- Modify: `apple/Skikaart/Views/MapScreen.swift`
- Modify: `apple/SkikaartUITests/SkikaartUITests.swift`
- Modify: `scripts/simulator-native-screens.sh`

**Interfaces:**
- Consumes: `model.runPicker`, `model.runs`, `model.runFill.progress`, `model.runProfiles.cached`, `selectInRunPicker`, `openRunDetailsFromPicker`, `closeRunPicker`, `isRunPickerVisible`, `RunPickerCallout`, `PisteFormat`.
- Produces: accessibility-ID's `picker.carousel` (waarde = naam van de gekozen piste), `picker.closeButton`, `picker.filterNotice`.

- [ ] **Step 1: Carrousel** — kaartjes van 260 pt breed en minimaal 104 pt hoog (ze groeien mee met grote tekst), hoek 24. Gebruik `LazyHStack(spacing: 10)`, `.scrollTargetBehavior(.viewAligned)`, `.scrollPosition(id:)` gekoppeld aan de gekozen sleutel en `contentMargins` om het midden te centreren. Alles in een eigen `GlassEffectContainer(spacing: 4)`.
  - Het gekozen kaartje krijgt `.regular.tint(kleur.opacity(0.18)).interactive()` en een rand van 1,5 pt in de pistekleur. Voor zwarte pistes in donkere modus is die rand `#9aa4b2`.
  - De andere kaartjes krijgen `.regular.interactive()` en `scaleEffect(0.95)`; hun inhoud (niet het glas) krijgt `.opacity(0.75)`. Een tik op zo'n kaartje schuift het naar het midden (`scrollPosition`) en kiest het.
  - Inhoud: badge en `difficultyLabel.uppercased()` (11 pt bold), `displayTitle` (18 pt semibold) en `cardSubtitle`. Tijdens `progress.isPlaying` toont het gekozen kaartje hoogte en afstand met de kleine labels HOOGTE en AFSTAND.
  - Een nieuw gecentreerd kaartje roept `selectInRunPicker` aan en geeft een `UISelectionFeedbackGenerator`-tik. Een tik op het middelste kaartje of een veeg omhoog (meer dan 40 pt) roept `openRunDetailsFromPicker` aan.
  - VoiceOver: de container is één element met `accessibilityAdjustableAction` (vorige of volgende), een label via `cardAccessibility` en een standaardactie die de details opent.
- [ ] **Step 2: ✕ en filtermelding** — de ✕ is een glazen cirkel van 40 pt rechts boven de carrousel, met label "Sluit pistekiezer" en actie `closeRunPicker`. De filtermelding is een kleine glazen capsule links boven de carrousel en verschijnt alleen als `filterNotice != nil`.
- [ ] **Step 3: MapScreen**
  - Overlay onderin binnen de safe area, alleen als `isRunPickerVisible`, met `glassEffectTransition(.materialize)`. De safe area houdt al rekening met de tabbalk en de skidagbalk (`tabViewBottomAccessory` in `RootTabView`). Controleer tijdens het opnemen dat de carrousel boven de skidagbalk staat.
  - Het label staat in een overlay over het hele scherm. `avoid` meet je met `onGeometryChange` van `MapControlsView`.
  - Kaartmarge onder (`sheetBottomInset`): de bestaande waarde (96, of 148 tijdens het opnemen) plus de gemeten hoogte van de carrousel-overlay (`onGeometryChange`, vóór de eerste meting 172) als de pistekiezer zichtbaar is.
  - Nieuwe param `cameraTopInset` voor `SkiMapView`: 200 als de pistekiezer zichtbaar is, anders 68 (vervangt `topPad`).
  - `.sheet(item:)` krijgt een eigen `Binding`. Een setter met `nil` terwijl `activeMapSheet == .area` roept `mapSheetSwipedAway()` aan.
  - De detent-`selection` krijgt een eigen `Binding` die `userChangedSheetDetent` aanroept.
  - Een tik op een lege plek op de kaart (`onEmptyTap`) sluit de pistekiezer als die open is. Het kiezen van een routepunt gaat zoals nu voor.
- [ ] **Step 4: UI-test** `test13_pistekiezerVegenDetailsEnTerug`:
  - Start met `launchApp(start: "gebied/7c2f2690d339/pistekiezer/26")`. Controleer dat `picker.carousel` bestaat (timeout 25) en maak `capture("13-pistekiezer", app:)`.
  - Lees de waarde, doe `swipeLeft()` en wacht tot de waarde verandert.
  - Tik op `picker.carousel` en controleer dat `run.routeButton` bestaat (timeout 15).
  - Doe `swipeDown()` op de titel van de details en controleer dat `picker.carousel` weer bestaat (timeout 10).
  - Tik op `picker.closeButton` en controleer dat `picker.carousel` binnen 5 s verdwijnt.
- [ ] **Step 5: Schermafdrukken** — voeg na regel 65 `shot 3b-native-pistekiezer light "gebied/7c2f2690d339/pistekiezer/26" 22` toe, en na regel 82 `shot 11b-native-dark-pistekiezer dark "gebied/7c2f2690d339/pistekiezer/26" 18`.
- [ ] **Step 6: Run lokaal** de npm-controles, inclusief `lint:glass` 0/0. **Commit** — `git commit -m "feat(pistekiezer): glazen carrousel, label en sluiten op de kaart"`

### Task 10: Controlemoment stap 2

- [ ] Na akkoord van de eigenaar: push, `gh workflow run ios.yml --ref feat/pistekiezer`. Controleer in de log `RunPickerStateTests`, `PisteFormatTests` en `RunCalloutPlacementTests`, `test13_pistekiezerVegenDetailsEnTerug` groen, en bekijk de schermafdrukken `13-pistekiezer` licht en donker naast de mockup. De bestaande `test02` moet nog slagen.

---

## Stap 3 — Pillen

### Task 11: Gebiedspil met aantal pistes en weerpil

**Files:**
- Create: `apple/Skikaart/Views/MapPillText.swift`
- Modify: `apple/Skikaart/Views/MapScreen.swift` (overlay linksboven, regels 56-140)
- Test: `apple/SkikaartTests/MapPillTextTests.swift`

**Interfaces:**
- Consumes: `model.activeWeather` (`summit.temperatureC`, `summit.weatherCode`, `summitElevation`), `WeatherStore.symbolName(for:)`, `openWeather`, `openAreaOverviewFromPill`.
- Produces:

```swift
public enum MapPillText {
    public static func areaSubtitle(runCount: Int) -> String                  // "1 piste", "5 pistes"
    public static func temperature(_ celsius: Double) -> String                // "−4°" (U+2212), "0°", "3°"
    public static func weatherSubtitle(summitElevation: Int?) -> String?       // "top 2.750 m" of nil
}
```

- [ ] **Step 1: Write the failing tests**: `areaSubtitle(runCount: 1) == "1 piste"`, `areaSubtitle(runCount: 5) == "5 pistes"`, `temperature(-3.6) == "−4°"`, `temperature(-0.4) == "0°"`, `temperature(2.5) == "3°"`, `weatherSubtitle(summitElevation: 2750) == "top 2.750 m"`, `weatherSubtitle(summitElevation: nil) == nil`.
- [ ] **Step 2: Implement en bouw in**:
  - De gebiedspil krijgt een tweede regel (`areaSubtitle`) en een tik doet `openAreaOverviewFromPill`. Het ID `map.reopenAreaPill` blijft.
  - De weerpil is een knop met het symbool, `temperature` en `weatherSubtitle`. Een tik doet `openWeather`. ID `map.weatherPill`, `glassEffectID("weatherPill")`. Zonder `activeWeather` is er geen pil.
  - `ViewThatFits(in: .horizontal)`: naast elkaar, anders onder elkaar. Alles blijft in de bestaande `GlassEffectContainer`.
  - Beide pillen zijn alleen zichtbaar zonder open sheet, zoals nu.
- [ ] **Step 3: Commit** — `git commit -m "feat(kaart): gebiedspil met aantal pistes en weerpil"`

---

## Stap 4 — Detailkop

### Task 12: Starthoogte en tegels in de pistedetails

**Files:**
- Modify: `apple/Skikaart/Views/RunDetailView.swift` (kop rond regels 33-48, metriekenrij regels 84-97)

**Interfaces:**
- Consumes: `RunSummary.displayTitle`, `PisteFormat.startLine`, `PisteFormat.length`, `stats.series.heights.first`, `stats.vertical`, `stats.maxGradient`.

- [ ] **Step 0: Titel** — vervang de private `titleText` door `run.displayTitle` (Task 6), zodat details, kaartje en label dezelfde regel gebruiken.
- [ ] **Step 1: Ondertitel** — met profiel: `PisteFormat.startLine(difficulty: run.difficultyLabel, startAltitude: stats.series.heights.first)`. Zonder profiel blijft de huidige tekst (soort piste · gebied).
- [ ] **Step 2: Tegels** — vervang de rij `MetricColumn`s door drie tegels in een `Grid` of `HStack` met spacing 8. Elke tegel krijgt `.background(.fill.tertiary, in: .rect(cornerRadius: 16))`, zonder glas. Erin: de waarde (`.title3.bold()`, `monospacedDigit`) en het label (`.caption`, "lengte", "hoogteverschil", "steilste stuk"). De waarden zijn `PisteFormat.length(run.length)`, "\(vertical) m ↓" en "\(maxGradient)%". Tijdens het laden staat er "…", bij een fout "–", zoals nu.
- [ ] **Step 3: Run lokaal** de npm-controles. **Commit** — `git commit -m "feat(details): starthoogte en tegels in de pistekop"`

### Task 13: Eindcontrole

- [ ] **Step 1:** Loop spec §3.2 regel voor regel na tegen de code en vink elke overgang af. Een afwijking wordt een extra taak.
- [ ] **Step 2:** Lokaal: `npm run build:core && npm run typecheck && npm test && npm run lint:glass`. Alles groen en de linter op 0/0.
- [ ] **Step 3:** Na akkoord van de eigenaar: push en een CI-run. Alle Swift-tests en XCUITests zijn groen, en de schermafdrukken `3b`/`11b` en `13-pistekiezer` worden bekeken.
- [ ] **Step 4:** Leg de eigenaar de keuzes voor: versie (`2.7.0`), PR en TestFlight. Voer niets daarvan uit zonder expliciet akkoord.

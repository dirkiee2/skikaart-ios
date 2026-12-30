# Watch-schermen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** De Watch-app toont de skidag in losse schermen met grote cijfers.

**Architecture:** De iPhone stuurt drie extra velden mee in `WatchSkiDay`. Pure logica (welke schermen, hoogtelijn) staat in `apple/Shared` en `WatchFigures`, zodat de iOS-tests die dekken. De Watch toont een horizontale `TabView` (knoppen, cijfers) met daarin een verticale (`.verticalPage`).

**Tech Stack:** SwiftUI watchOS 26, Swift Charts, HealthKit, WatchConnectivity, Swift Testing, XCUITest.

**Spec:** docs/superpowers/specs/2026-12-30-watch-schermen-design.md

## Global Constraints
- Swift 6 met volledige concurrencycontrole, watchOS 26.0+, Nederlandse teksten.
- Oude berichten zonder de nieuwe velden blijven leesbaar.
- Alleen TestFlight, `MARKETING_VERSION` 2.26.0. Upload alleen als alle rondes slagen.

## Review Focus
- Bericht van een oudere iPhone-versie: scherm Afdaling toont "Nog geen afdaling", geen fout.
- iPhone buiten bereik tijdens de opname: cijfers blijven staan met tijdstip, knoppen voor de opname verdwijnen.
- Gat in de hoogtemetingen (tunnel, pauze): de lijn wordt onderbroken, niet doorgetrokken.
- Het gekozen scherm verdwijnt (groep verlaten, training uit): terug naar het eerste scherm.
- Stoppen of pauzeren terwijl de knoppen in beeld zijn: na een nieuwe start staan de cijfers weer voor.

### Task 1: Gegevens van de iPhone
**Files:** `apple/Shared/WatchSkiDay.swift`, `apple/Shared/WatchPage.swift` (nieuw), `apple/Skikaart/Services/WatchFigures.swift` (nieuw), `apple/Skikaart/Services/WatchLink.swift`, test `apple/SkikaartTests/WatchPageTests.swift`

**Produces:**
- `WatchSkiDay.Run { number, meters, vertical, topSpeedKmh, skiing }`, `WatchSkiDay.Heights { end: Date, values: [Int?] }` met `static let step = 40.0`, `slots = 45` en `var line: [Sample]`
- `WatchSkiDay.topSpeedKmh`, `.run`, `.heights` (optioneel)
- `WatchPage.visible(_ day: WatchSkiDay, now: Date) -> [WatchPage]`
- `WatchFigures.run(_ stats: DayStats, skiing: Bool)`, `WatchFigures.heights(_ points: [TrackPoint], now: Date)`

- [ ] Tests voor bovenstaande regels, daarna de code
- [ ] `swift_only`-ronde groen, commit

### Task 2: Schermen op de Watch
**Files:** `apple/SkikaartWatch/SkiDayPages.swift` (nieuw), `SkikaartWatchApp.swift`, `WorkoutViews.swift`, `SkiWorkout.swift`, `apple/project.yml`, test `apple/SkikaartWatchUITests/SkikaartWatchUITests.swift`, `scripts/simulator-watch-ui-tests.sh`

**Produces:** kenmerken `watch.page.run`, `.today`, `.heights`, `.heart`, `.family`, `.controls`

- [ ] Schermtest door alle schermen, knoppen opzij, en zonder opname
- [ ] Beelden nakijken op 46 mm en op de kleinste Watch
- [ ] `watch_only`-ronde groen, commit

### Task 3: Testversie
- [ ] Testinstructies 2.26.0 in `docs/testflight-winter.md`
- [ ] Volledige ronde en donkere schermtests groen, dan uploaden naar TestFlight

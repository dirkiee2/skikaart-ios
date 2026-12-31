# Watch-afdaling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Na elke afdaling trilt de Watch en toont hij de cijfers van die afdaling met de pistenaam.

**Architecture:** De iPhone stuurt begin, einde en piste mee in `WatchSkiDay.Run`. Pure logica staat in `apple/Shared/RunFinish.swift` en `WatchFigures`, zodat de iOS-tests die dekken.

**Spec:** docs/superpowers/specs/2026-12-31-watch-afdaling-design.md

## Global Constraints
- Nieuwe velden zijn optioneel, berichten van een oudere iPhone blijven leesbaar.
- Alleen TestFlight, `MARKETING_VERSION` 2.27.0. Upload alleen met toestemming.

## Review Focus
- Afdaling groeit door na een korte stop: pas opnieuw trillen als hij minstens een minuut langer is.
- Pistenaam komt na de trilling: het overzicht vult aan zonder nieuwe trilling.
- iPhone met het scherm uit: herkenning en bericht gaan door.
- Watch-app opent midden op de dag: geen trilling voor een oude afdaling.
- Piste zonder nummer of naam: "Afdaling N".

### Task 1: Gegevens en regels
**Produces:** `WatchSkiDay.Run.start/end/piste`, `averageKmh`, `RunSignal.rings(_:now:)`, `PulseLog.add/average`, `WatchFigures.skiing/piste/run(_:skiing:matches:)`, `PisteFormat.matched(name:ref:)`
- [ ] Tests in `WatchPageTests`, daarna de code, `swift_only`-ronde groen

### Task 2: Watch
**Produces:** kenmerken `watch.run.done`, `watch.run.pulse`, voorbeeld `afdaling`
- [ ] Schermtest: tijdens het skiën een ander scherm open, na de afdaling springt hij naar het overzicht
- [ ] Beelden nakijken op 46 mm en op de kleinste Watch, `watch_only`-ronde groen

### Task 3: Testversie
- [ ] Testinstructies 2.27.0, volledige ronde en donkere schermtests groen, dan vragen of het naar TestFlight mag

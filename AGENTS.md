This is a native **SwiftUI iOS 26+** application (`apple/`) backed by a shared TypeScript core (`shared/` + `apple/core/` bundled into `apple/Skikaart/Resources/SkiCore.js` for Apple JavaScriptCore).

## Architecture

- `apple/Skikaart/` — Main SwiftUI app (iOS 26 Liquid Glass, MapLibre Native iOS via SPM, MapKit route previews, Swift Charts, ActivityKit Live Activities, CoreLocation background tracking).
- `apple/SkikaartWidgetExtension/` — WidgetKit widget & Live Activity (`SkiDayLiveActivity`, `SkiDayWidget`).
- `apple/Shared/` — Shared Swift models between app and widget extension (`SkiDayLiveShared.swift`, App Group `group.nl.skikaart.app`).
- `apple/SkikaartTests/` — Swift Testing unit tests (`SkiCoreTests`, `TrackStatsTests`, `NewFeaturesTests`).
- `apple/SkikaartUITests/` — Interactive XCUITest suite run on GitHub Actions iOS Simulator.
- `apple/project.yml` — XcodeGen project specification (`apple/Skikaart.xcodeproj` is generated and gitignored).
- `shared/` — Shared TypeScript domain logic synced from the web app (`scripts/sync-shared.mjs`). **Never edit `shared/` directly.**
- `apple/core/` — JavaScriptCore bridge (`entry.ts`, `polyfills.ts`, `build.mjs`, `golden.test.ts`) compiling `shared/` into `apple/Skikaart/Resources/SkiCore.js` (gitignored, built by `npm run build:core`).

## Commands

Run all checks locally before declaring any task done:

```bash
npm run build:core   # Bundle shared/ + apple/core/ into apple/Skikaart/Resources/SkiCore.js
npm run typecheck    # TypeScript check (tsc --noEmit)
npm test             # Vitest golden tests for SkiCore
npm run lint:glass   # Liquid Glass linter (must pass with 0 errors, 0 warnings)
```

## CI & Distribution

- `.github/workflows/ios.yml` — Runs `check` (`build:core`, `typecheck`, `test`, `lint:glass`) and `swiftui` (XcodeGen, Swift unit tests, light/dark simulator screenshots, and XCUITests) on every push to `main` and every PR.
- `.github/workflows/native-ui-tests.yml` — On-demand XCUITests in light or dark mode.
- `.github/workflows/native-testflight.yml` — Manual `workflow_dispatch` to archive, cloud-sign, and upload to App Store Connect / TestFlight.

## Rules

- Target **iOS 26.0+** with Swift 6 concurrency safety and native Liquid Glass (`docs/liquid-glass/SKILL.md`).
- Never edit `shared/` directly; put iOS-specific TypeScript bridge logic in `apple/core/entry.ts`.
- Never commit `apple/Skikaart.xcodeproj` or `apple/Skikaart/Resources/SkiCore.js` (both are generated).
- Bump `MARKETING_VERSION` in `apple/project.yml` for user-facing releases; `CURRENT_PROJECT_VERSION` is injected automatically from `github.run_number` in `native-testflight.yml`.

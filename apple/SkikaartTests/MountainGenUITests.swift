import Foundation
import Testing
@testable import Skikaart

@Suite("Vraag de berg: declaratieve GenUI-planner, GPS-fallback & skidag-inzichten")
struct MountainGenUITests {

    // MARK: - Test-fixtures

    private func makeArea(id: String = "gerlos", name: String = "Zillertal Arena") -> SkiArea {
        SkiArea(
            id: id,
            n: name,
            c: "AT",
            r: "Tirol",
            l: ["Gerlos", "Zell am Ziller"],
            p: [12.035, 47.225],
            b: [11.95, 47.18, 12.12, 47.27],
            rc: .europe,
            km: 150,
            runs: ["blue": [45], "red": [90], "black": [15]],
            lifts: 52,
            lt: ["gondola": 12, "chair_lift": 24],
            top: 2500,
            bot: 1250,
            w: nil
        )
    }

    private func makeRun(
        key: String,
        ref: String,
        name: String,
        difficulty: String,
        color: String,
        colorHex: String,
        label: String,
        length: Double,
        lon: Double = 12.04,
        lat: Double = 47.23
    ) -> RunSummary {
        RunSummary(
            key: key,
            props: RunProps(
                kind: "run",
                id: key,
                group: key,
                pisteType: "downhill",
                difficulty: difficulty,
                name: name,
                ref: ref,
                label: ref,
                isArea: false,
                groomed: "classic",
                lit: false,
                outside: false,
                area: "gerlos",
                selKey: "gerlos|\(key)",
                color: colorHex
            ),
            length: length,
            midpoint: [lon, lat],
            color: color,
            colorHex: colorHex,
            shape: "circle",
            difficultyLabel: label,
            kindLabel: "Piste"
        )
    }

    private func makeLift(
        id: String,
        name: String,
        liftType: String = "gondola",
        duration: Double? = 8,
        heating: Bool = true,
        bubble: Bool = true
    ) -> LiftSummary {
        LiftSummary(
            id: id,
            props: LiftProps(
                kind: "lift",
                id: id,
                liftType: liftType,
                name: name,
                ref: "",
                label: name,
                occupancy: 8,
                capacity: 2400,
                duration: duration,
                heating: heating,
                bubble: bubble,
                detachable: true,
                outside: false,
                area: "gerlos",
                selKey: "gerlos|\(id)"
            ),
            midpoint: [12.03, 47.22],
            typeLabel: liftType == "gondola" ? "Gondel" : "Stoeltjeslift"
        )
    }

    private func makePoi(
        id: String,
        name: String,
        kind: String,
        lon: Double,
        lat: Double,
        ele: Int? = 1950,
        onSlope: Bool = true
    ) -> Poi {
        Poi(id: id, name: name, kind: kind, lon: lon, lat: lat, ele: ele, onSlope: onSlope, near: "Piste 31")
    }

    private func makeWeather(windKmh: Double = 22, freshSnowCm: Double = 14) -> WeatherSnapshot {
        WeatherSnapshot(
            areaId: "gerlos",
            fetchedAt: 1_770_000_000_000,
            summitElevation: 2500,
            valleyElevation: 1250,
            summit: ElevationWeather(temperatureC: -6.2, weatherCode: 73, windSpeedKmh: windKmh, windGustsKmh: windKmh + 15, snowDepthCm: 120, snowfallCm: 3.0),
            valley: ElevationWeather(temperatureC: 0.4, weatherCode: 71, windSpeedKmh: 8, snowDepthCm: 45),
            days: [
                DailyWeather(date: "2026-02-10", weatherCode: 73, tempMaxC: -4, tempMinC: -11, valleyTempMaxC: 1, valleyTempMinC: -4, snowfallSumCm: freshSnowCm, windMaxKmh: windKmh),
            ]
        )
    }

    private func makeDaySummary(
        date: String,
        areaId: String? = "gerlos",
        locationName: String? = "Gerlos",
        runs: Int,
        skiMeters: Double,
        vertical: Double,
        topSpeedMs: Double
    ) -> TrackDaySummary {
        let stats = DayStats(
            points: [],
            runs: (0..<runs).map { idx in
                TrackSegment(kind: .run, from: idx, to: idx + 1, startT: Double(idx * 600_000), endT: Double((idx + 1) * 600_000), meters: skiMeters / Double(max(1, runs)), vertical: vertical / Double(max(1, runs)), topSpeed: topSpeedMs)
            },
            lifts: [],
            skiMeters: skiMeters,
            totalMeters: skiMeters + 4000,
            vertical: vertical,
            topSpeed: topSpeedMs,
            overallTopSpeed: topSpeedMs,
            avgMovingSpeed: 9.0,
            currentSpeed: 0,
            maxAlt: 2450,
            skiSeconds: 7200,
            movingSeconds: 10800,
            totalSeconds: 18000,
            startT: 1_770_000_000_000,
            endT: 1_770_018_000_000
        )
        return TrackDaySummary(
            date: date,
            areaId: areaId,
            locationName: locationName,
            source: "slopes",
            stats: stats
        )
    }

    private func makeContext(
        withArea: Bool = true,
        skiedKeys: Set<String> = ["31"],
        userCoordinate: GeoCoordinate? = nil,
        mapCenter: GeoCoordinate? = nil,
        weather: WeatherSnapshot? = nil,
        days: [TrackDaySummary] = []
    ) -> MountainQuestionContext {
        let area = makeArea()
        let runs = [
            makeRun(key: "31", ref: "31", name: "Isskogel Tal", difficulty: "easy", color: "blue", colorHex: "#1a66d1", label: "Blauw", length: 2400),
            makeRun(key: "32", ref: "32", name: "Ebenfeld", difficulty: "easy", color: "blue", colorHex: "#1a66d1", label: "Blauw", length: 1800),
            makeRun(key: "36", ref: "36", name: "Krummbach", difficulty: "intermediate", color: "red", colorHex: "#d8283a", label: "Rood", length: 3600),
            makeRun(key: "39", ref: "39", name: "Fussalm Steilhang", difficulty: "advanced", color: "black", colorHex: "#18181b", label: "Zwart", length: 1450),
        ]
        let lifts = [
            makeLift(id: "l1", name: "Isskogelbahn", liftType: "gondola", duration: 9, heating: true, bubble: true),
            makeLift(id: "l2", name: "Ebenfeld X-Press", liftType: "chair_lift", duration: 6, heating: true, bubble: true),
        ]
        let pois = [
            makePoi(id: "poi-hut", name: "Seppi's am Isskogel", kind: "restaurant", lon: 12.036, lat: 47.226, ele: 2250),
            makePoi(id: "poi-view", name: "Übergangsjoch Panorama", kind: "viewpoint", lon: 12.045, lat: 47.232, ele: 2500),
            makePoi(id: "poi-valley", name: "Isskogel Talstation", kind: "station", lon: 12.025, lat: 47.221, ele: 1250),
        ]

        return MountainQuestionContext(
            activeArea: withArea ? area : nil,
            runs: withArea ? runs : [],
            lifts: withArea ? lifts : [],
            pois: withArea ? pois : [],
            skiedRunKeys: withArea ? skiedKeys : [],
            activeWeather: withArea ? (weather ?? makeWeather()) : nil,
            userCoordinate: userCoordinate,
            mapCenter: mapCenter,
            daySummaries: days,
            areaNamesById: ["gerlos": "Zillertal Arena"],
            suggestedAreas: [area]
        )
    }

    private static func mockSuccessRoutePlanner() -> MountainRoutePlanner {
        { from, to, _ in
            RoutePlanOutcome(
                ok: true,
                error: nil,
                result: RouteResult(
                    steps: [],
                    seconds: 720,
                    lines: [RouteLine(kind: "run", coords: [[from.lon, from.lat], [to.lon, to.lat]], difficulty: "easy")]
                ),
                legs: [
                    RouteLeg(kind: "lift", lift: nil, runs: nil, seconds: 360, meters: 1200, down: false, hardest: nil, coords: nil),
                    RouteLeg(kind: "run", lift: nil, runs: nil, seconds: 360, meters: 2400, down: true, hardest: "easy", coords: nil),
                ]
            )
        }
    }

    // MARK: - Tests

    @Test("Snelle chips passen zich aan op geopend gebied, geskiede pistes en skidag-geschiedenis")
    func quickChipsAdaptToContext() {
        let day = makeDaySummary(date: "2026-02-10", runs: 14, skiMeters: 34_000, vertical: 5_200, topSpeedMs: 19.5)

        let withAreaAndSkied = makeContext(withArea: true, skiedKeys: ["31"], days: [day])
        let chips1 = MountainLocalPlanner.quickChips(for: withAreaAndSkied)
        #expect(chips1.first?.intent == .unskiedRuns)
        #expect(chips1.contains(where: { $0.intent == .nearbyFood }))
        #expect(chips1.contains(where: { $0.intent == .routeToValley }))
        #expect(chips1.contains(where: { $0.intent == .weatherNow }))
        #expect(chips1.contains(where: { $0.intent == .bestSkiDay }))

        let withoutSkied = makeContext(withArea: true, skiedKeys: [], days: [])
        let chips2 = MountainLocalPlanner.quickChips(for: withoutSkied)
        #expect(chips2.first?.intent == .blueRuns)
        #expect(!chips2.contains(where: { $0.intent == .bestSkiDay }))

        let withoutAreaWithDays = makeContext(withArea: false, days: [day])
        let chips3 = MountainLocalPlanner.quickChips(for: withoutAreaWithDays)
        #expect(chips3.map(\.intent) == [.fastestSkiDay, .bestSkiDay, .seasonOverview])
    }

    @Test("Vraag-detectie onderscheidt losse pistenummers van natuurlijke vragen")
    func detectsNaturalQuestionsVersusKeywords() {
        #expect(!MountainLocalPlanner.looksLikeNaturalQuestion("14"))
        #expect(!MountainLocalPlanner.looksLikeNaturalQuestion("Ischgl"))
        #expect(MountainLocalPlanner.looksLikeNaturalQuestion("Welke rode pistes heb ik nog niet geskied?"))
        #expect(MountainLocalPlanner.looksLikeNaturalQuestion("Blauwe piste naar lunchhut"))
        #expect(MountainLocalPlanner.looksLikeNaturalQuestion("weer"))

        // Vaste chip en korte eenduidige vraag gaan over het snelle lokale pad (<50 ms)
        #expect(MountainLocalPlanner.shouldUseFastLocalPath(query: "Lunchhut dichtbij", directIntent: .nearbyFood))
        #expect(MountainLocalPlanner.shouldUseFastLocalPath(query: "Nog niet geskied", directIntent: nil))
        // Complexere vrije vraag met meerdere voorwaarden is geschikt voor FoundationModels
        #expect(!MountainLocalPlanner.shouldUseFastLocalPath(query: "Waar kan ik rustig lunchen zonder zwarte pistes en met uitzicht?", directIntent: nil))
    }

    @Test("Nog niet geskiede pistes filteren op kleur en geverifieerde sleutels")
    func unskiedRunsFilteredByDifficulty() async {
        let ctx = makeContext(withArea: true, skiedKeys: ["31"])
        let canvas = await MountainLocalPlanner.answer(
            query: "Welke blauwe pistes heb ik nog niet geskied?",
            context: ctx
        )

        #expect(canvas.engineSource == .localDeterministic)
        let runBlock = canvas.blocks.compactMap { block -> [RunSummary]? in
            if case let .runList(_, _, runs, _, _) = block { return runs }
            return nil
        }.first
        #expect(runBlock?.map(\.key) == ["32"])
        #expect(!canvas.followUps.isEmpty)
    }

    @Test("Lunchhut + blauwe route buiten GPS-gebied meldt eerlijk fallback-startpunt")
    func foodRouteOutsideGPSAreaReportsOriginFallback() async {
        // Gebruiker zit thuis in Nederland (ver buiten Tirol)
        let nlCoord = GeoCoordinate(lon: 5.12, lat: 52.09)
        let ctx = makeContext(withArea: true, userCoordinate: nlCoord)

        let capturedMax = LockBox<MaxDifficulty?>(nil)
        let basePlanner = Self.mockSuccessRoutePlanner()
        let planner: MountainRoutePlanner = { from, to, maxDiff in
            capturedMax.set(maxDiff)
            return await basePlanner(from, to, maxDiff)
        }

        let canvas = await MountainLocalPlanner.answer(
            query: "Alleen blauwe piste naar een lunchhut",
            context: ctx,
            routePlanner: planner
        )

        #expect(capturedMax.get() == .easyStrict)

        let routeBlock = canvas.blocks.compactMap { block -> (RouteEndpoint, MountainOriginNotice?)? in
            if case let .routeAction(_, _, _, to, _, _, notice) = block {
                return (to, notice)
            }
            return nil
        }.first
        #expect(routeBlock?.0.label == "Seppi's am Isskogel")
        #expect(routeBlock?.1 != nil)
        #expect(routeBlock?.1?.message.contains("geen GPS") == true)

        // Controleer dat ook de plekkenlijst is opgenomen met echt geverifieerd POI-id
        let placeIds = canvas.blocks.compactMap { block -> [String]? in
            if case let .placeList(_, _, places, _, _) = block { return places.map(\.id) }
            return nil
        }.first
        #expect(placeIds?.contains("poi-hut") == true)
    }

    @Test("Binnen het skigebied gebruikt GPS direct 'Mijn locatie' zonder fallback-melding")
    func inAreaGPSUsesUserLocationWithoutFallbackNotice() {
        let insideCoord = GeoCoordinate(lon: 12.035, lat: 47.226)
        let ctx = makeContext(withArea: true, userCoordinate: insideCoord)
        let origin = MountainLocalPlanner.resolveOrigin(in: ctx)

        #expect(origin?.isUserGPSInArea == true)
        #expect(origin?.endpoint.label == "Mijn locatie")
        #expect(origin?.fallbackNote == nil)
    }

    @Test("Terug naar dal zonder zwart plant route met MaxDifficulty.intermediate naar dalstation")
    func routeToValleyWithoutBlack() async {
        let insideCoord = GeoCoordinate(lon: 12.04, lat: 47.23)
        let ctx = makeContext(withArea: true, userCoordinate: insideCoord)

        let capturedTarget = LockBox<RouteEndpoint?>(nil)
        let capturedMax = LockBox<MaxDifficulty?>(nil)
        let basePlanner = Self.mockSuccessRoutePlanner()
        let planner: MountainRoutePlanner = { from, to, maxDiff in
            capturedTarget.set(to)
            capturedMax.set(maxDiff)
            return await basePlanner(from, to, maxDiff)
        }

        let canvas = await MountainLocalPlanner.answer(
            query: "Hoe kom ik zonder zwart terug naar het dal?",
            context: ctx,
            routePlanner: planner
        )

        #expect(capturedMax.get() == .intermediate)
        #expect(capturedTarget.get()?.label == "Isskogel Talstation")
        let hasRouteBlock = canvas.blocks.contains { block in
            if case .routeAction = block { return true }
            return false
        }
        #expect(hasRouteBlock)
    }

    @Test("Weervraag met harde wind toont bergweer-kaart én beschutte-liften vervolgchip")
    func weatherHighWindAddsShelteredLiftFollowUp() async {
        let windy = makeWeather(windKmh: 48, freshSnowCm: 20)
        let ctx = makeContext(withArea: true, weather: windy)

        let canvas = await MountainLocalPlanner.answer(
            query: "Hoe is de wind bovenop de berg?",
            context: ctx
        )

        let hasWeather = canvas.blocks.contains { block in
            if case .weather = block { return true }
            return false
        }
        #expect(hasWeather)
        #expect(canvas.followUps.contains(where: { $0.title.localizedCaseInsensitiveContains("Beschutte liften") }))
    }

    @Test("Skidag-geschiedenis werkt ook zonder geopend skigebied: snelste dag, vergelijking en seizoenen")
    func skiHistoryQueriesWorkWithoutActiveArea() async {
        let days = [
            makeDaySummary(date: "2026-02-10", locationName: "Gerlos", runs: 16, skiMeters: 36_000, vertical: 6_200, topSpeedMs: 21.0),
            makeDaySummary(date: "2026-02-09", locationName: "Zell am Ziller", runs: 10, skiMeters: 22_000, vertical: 3_800, topSpeedMs: 17.0),
            makeDaySummary(date: "2025-01-18", locationName: "Ischgl", runs: 12, skiMeters: 28_000, vertical: 4_500, topSpeedMs: 18.5),
        ]
        let ctx = makeContext(withArea: false, days: days)

        // 1. Snelste afdaling
        let speedCanvas = await MountainLocalPlanner.answer(
            query: "Wat was mijn snelste afdaling?",
            directIntent: .fastestSkiDay,
            context: ctx
        )
        let topSpeedDate = speedCanvas.blocks.compactMap { block -> String? in
            if case let .skiDayHighlights(_, _, items) = block { return items.first?.date }
            return nil
        }.first
        #expect(topSpeedDate == "2026-02-10")

        // 2. Vergelijking specifieke dag met gemiddelde
        let compareCanvas = await MountainLocalPlanner.answer(
            query: "Vergelijk 10 februari met mijn gemiddelde skidag",
            context: ctx
        )
        let compareSummary = compareCanvas.blocks.compactMap { block -> String? in
            if case let .summary(_, headline, detail, _) = block { return "\(headline) \(detail ?? "")" }
            return nil
        }.first ?? ""
        #expect(compareSummary.contains("10 feb 2026"))
        #expect(compareSummary.contains("+"))

        // 3. Seizoensoverzicht (2 seizoenen: 2025/2026 en 2024/2025)
        let seasonCanvas = await MountainLocalPlanner.answer(
            query: "Geef mijn seizoensoverzicht",
            directIntent: .seasonOverview,
            context: ctx
        )
        let seasonIds = seasonCanvas.blocks.compactMap { block -> [String]? in
            if case let .seasonSummary(_, _, seasons, _, _, _) = block { return seasons.map(\.id) }
            return nil
        }.first
        #expect(seasonIds == ["2025/2026", "2024/2025"])
    }

    @Test("Bergvraag zonder geopend skigebied biedt directe skigebied-keuzekaart")
    func mountainQuestionWithoutActiveAreaOffersAreaPicker() async {
        let ctx = makeContext(withArea: false, days: [])
        let canvas = await MountainLocalPlanner.answer(
            query: "Waar is een lunchhut in de buurt?",
            context: ctx
        )

        let areaIds = canvas.blocks.compactMap { block -> [String]? in
            if case let .areaList(_, _, areas) = block { return areas.map(\.id) }
            return nil
        }.first
        #expect(areaIds == ["gerlos"])
    }

    @Test("Woordgrens-matching voorkomt verkeerde hits op deelwoorden zoals 'zonder' ('zon') en 'beschikbaar' ('bar')")
    func wordBoundaryMatchingPreventsFalsePositives() async {
        #expect(MountainLocalPlanner.detectPlaceCategory(from: MountainLocalPlanner.normalize("welke pistes zijn beschikbaar")) == nil)
        #expect(MountainLocalPlanner.detectPlaceCategory(from: MountainLocalPlanner.normalize("lunchhut dichtbij")) == .food)

        let ctx = makeContext(withArea: true)
        let canvas = await MountainLocalPlanner.answer(
            query: "Welke pistes zijn beschikbaar zonder zwart?",
            context: ctx
        )
        let hasRunList = canvas.blocks.contains { block in
            if case .runList = block { return true }
            return false
        }
        #expect(hasRunList)
    }

    @Test("Een traag taalmodel laat je niet wachten: na de limiet antwoordt de app zelf")
    func slowModelGivesWayToLocalAnswer() async {
        let began = ContinuousClock.now
        let late = await MountainAssistantService.answer(within: .milliseconds(100)) { _ in
            // Reageert ook niet op afbreken.
            await Task.detached { try? await Task.sleep(for: .seconds(5)) }.value
            return SkiGenUICanvas(query: "laat", blocks: [])
        }
        #expect(late == nil)
        #expect(ContinuousClock.now - began < .seconds(3))

        let local = await MountainLocalPlanner.answer(query: "Welke rode pistes zijn er?", context: makeContext())
        let runs = local.blocks.compactMap { block -> [RunSummary]? in
            if case let .runList(_, _, runs, _, _) = block { return runs }
            return nil
        }.flatMap { $0 }
        #expect(runs.map(\.key) == ["36"])
    }

    @Test("Een antwoord binnen de limiet blijft, en na het model telt de limiet niet meer")
    func modelAnswerInTimeIsKept() async {
        let quick = await MountainAssistantService.answer(within: .seconds(5)) { _ in
            SkiGenUICanvas(query: "snel", blocks: [])
        }
        #expect(quick?.query == "snel")

        let route = await MountainAssistantService.answer(within: .milliseconds(200)) { modelDone in
            modelDone()
            try? await Task.sleep(for: .milliseconds(600))
            return SkiGenUICanvas(query: "route", blocks: [])
        }
        #expect(route?.query == "route")

        let unavailable = await MountainAssistantService.answer(within: .seconds(5)) { _ in nil }
        #expect(unavailable == nil)
    }
}

/// Eenvoudige thread-veilige doos voor async test-assertions onder Swift 6 strict concurrency.
private final class LockBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T

    init(_ initial: T) {
        self.value = initial
    }

    func set(_ newValue: T) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

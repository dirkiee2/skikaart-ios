import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Centrale regielaag voor "Vraag de berg":
/// - Vaste chips en eenduidige vragen lopen direct (<50 ms) via `MountainLocalPlanner`.
/// - Vrije natuurlijke vragen gebruiken op iOS 26+ on-device Apple `FoundationModels` met tools en streaming,
///   en vallen bij ontbrekende beschikbaarheid, taal of fout geruisloos terug op `MountainLocalPlanner`.
public enum MountainAssistantService {
    /// Zo lang krijgt het taalmodel. Daarna antwoordt de app zelf, zodat je op de piste niet blijft wachten.
    static let modelLimit: Duration = .seconds(8)

    /// Geeft `nil` als `work` te lang duurt, en wacht dan ook niet tot het afbreken klaar is.
    /// Roept `work` zijn argument aan, dan is het model klaar en geldt de limiet niet meer.
    static func answer(
        within limit: Duration,
        _ work: @escaping @Sendable (@escaping @Sendable () -> Void) async -> SkiGenUICanvas?
    ) async -> SkiGenUICanvas? {
        let (results, finish) = AsyncStream.makeStream(of: SkiGenUICanvas?.self)
        let clock = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            finish.yield(nil)
            finish.finish()
        }
        let job = Task {
            finish.yield(await work { clock.cancel() })
            finish.finish()
        }
        defer {
            clock.cancel()
            job.cancel()
        }
        for await result in results { return result }
        return nil
    }

    public static func answer(
        query: String,
        directIntent: MountainDirectIntent? = nil,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner? = nil,
        onPartial: (@Sendable (SkiGenUICanvas) async -> Void)? = nil
    ) async -> SkiGenUICanvas {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SkiGenUICanvas(query: "", blocks: [], followUps: [], isStreaming: false, engineSource: .localDeterministic)
        }

        // 1. Snelle lokale route voor vaste chips en korte eenduidige vragen (<50 ms).
        if MountainLocalPlanner.shouldUseFastLocalPath(query: trimmed, directIntent: directIntent) {
            return await MountainLocalPlanner.answer(
                query: trimmed,
                directIntent: directIntent,
                context: context,
                routePlanner: routePlanner
            )
        }

        // 2. Vrije natuurlijke vraag -> on-device Apple FoundationModels met streaming en tools (indien beschikbaar).
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let aiCanvas = await answer(within: modelLimit) { modelDone in
                await MountainFoundationModelsEngine.answerIfAvailable(
                    query: trimmed,
                    context: context,
                    routePlanner: routePlanner,
                    onPartial: onPartial,
                    modelDone: modelDone
                )
            }
            if let aiCanvas { return aiCanvas }
        }
        #endif

        // 3. Geruisloze deterministische fallback (oudere toestellen, simulator, taal of fout).
        return await MountainLocalPlanner.answer(
            query: trimmed,
            directIntent: directIntent,
            context: context,
            routePlanner: routePlanner
        )
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
enum MountainFoundationModelsEngine {

    // MARK: - Compact @Generable UI-plan (laag tokenbudget, nul hallucinatie door geverifieerde data-resolutie)

    @Generable
    struct GeneratedMountainPlan {
        @Guide(description: "Korte Nederlandse kopregel van maximaal 9 woorden die de vraag direct beantwoordt.")
        var headline: String

        @Guide(description: "Eén beknopte Nederlandse toelichting van maximaal 22 woorden, uitsluitend gebaseerd op opgehaalde gegevens.")
        var detail: String

        @Guide(description: "Hoofdblok: kies één uit runs, lifts, places, routeToPlace, routeToValley, weather, historySpeed, historyBest, historyCompare of historySeasons.")
        var primaryBlock: String

        @Guide(description: "Moeilijkheidsgraad voor pistes of route: all, easy, easyStrict, intermediate of advanced.")
        var difficulty: String

        @Guide(description: "Zet op true als de gebruiker vraagt naar pistes die nog niet geskied zijn.")
        var onlyUnskied: Bool

        @Guide(description: "Categorie voor plekken: food, views, practical, services of all.")
        var placeCategory: String

        @Guide(description: "Optionele naam van een specifieke hut, piste, lift of plaats uit de vraag, anders leeg.")
        var focusName: String

        @Guide(description: "Twee korte Nederlandse vervolgknoppen van 2 tot 4 woorden om verder te verfijnen.")
        var followUpLabels: [String]
    }

    // MARK: - Compacte Sendable Tools (geven altijd maximaal top-5 echte Skikaart-gegevens terug)

    struct RunsLookupTool: Tool {
        let name = "lookupRuns"
        let description = "Zoekt echte pistes in het geopende skigebied, gefilterd op moeilijkheid en al dan niet geskied."
        let context: MountainQuestionContext

        @Generable
        struct Arguments {
            @Guide(description: "Filter: all, easy, intermediate of advanced.")
            var difficulty: String
            @Guide(description: "Zet op true om alleen nog niet geskiede pistes op te halen.")
            var onlyUnskied: Bool
        }

        func call(arguments: Arguments) async throws -> String {
            guard let area = context.activeArea else {
                return "Geen skigebied geopend."
            }
            let diff = MountainDifficultyFilter(rawValue: arguments.difficulty.lowercased()) ?? .all
            let runs = MountainLocalPlanner.filterRuns(
                in: context,
                difficulty: diff,
                onlyUnskied: arguments.onlyUnskied
            )
            if runs.isEmpty {
                return "0 passende pistes in \(area.n) (totaal \(context.runs.count), al geskied \(context.skiedRunKeys.count))."
            }
            let top = runs.prefix(5).map { run in
                let label = run.props.name.isEmpty ? "Piste \(run.props.ref)" : "\(run.props.ref) \(run.props.name)"
                let km = PisteFormat.length(run.length)
                let mark = context.skiedRunKeys.contains(run.key) ? "geskied" : "open"
                return "\(label) (\(run.difficultyLabel), \(km), \(mark))"
            }
            return "\(runs.count) pistes in \(area.n): \(top.joined(separator: "; "))."
        }
    }

    struct PlacesLookupTool: Tool {
        let name = "lookupPlaces"
        let description = "Zoekt echte berghutten, restaurants, uitzichtpunten, WC/EHBO of parkeerplaatsen in het geopende skigebied."
        let context: MountainQuestionContext

        @Generable
        struct Arguments {
            @Guide(description: "Categorie: food, views, practical, services of all.")
            var category: String
            @Guide(description: "Optioneel trefwoord of leeg.")
            var keyword: String
        }

        func call(arguments: Arguments) async throws -> String {
            guard let area = context.activeArea else {
                return "Geen skigebied geopend."
            }
            let cat = MountainPlaceCategory(rawValue: arguments.category.lowercased()) ?? .food
            let places = MountainLocalPlanner.filterPlaces(
                in: context,
                category: cat,
                keyword: arguments.keyword.isEmpty ? nil : arguments.keyword
            )
            if places.isEmpty {
                return "Geen plekken gevonden in \(area.n) voor categorie \(cat.rawValue)."
            }
            let top = places.prefix(5).map { item in
                let dist = item.distanceMeters.map { MountainLocalPlanner.formatShortDistance($0) } ?? ""
                return dist.isEmpty ? item.poi.name : "\(item.poi.name) (\(dist))"
            }
            return "\(places.count) plekken in \(area.n): \(top.joined(separator: "; "))."
        }
    }

    struct WeatherLookupTool: Tool {
        let name = "lookupWeather"
        let description = "Haalt het actuele bergweer (temperatuur top/dal, wind, verse sneeuw) op voor het geopende gebied."
        let context: MountainQuestionContext

        @Generable
        struct Arguments {}

        func call(arguments: Arguments) async throws -> String {
            guard let area = context.activeArea else { return "Geen skigebied geopend." }
            guard let w = context.activeWeather else { return "Geen weerbericht geladen voor \(area.n)." }
            let cond = WMOWeather.label(for: w.summit.weatherCode)
            let topT = Int(w.summit.temperatureC.rounded())
            let wind = Int(w.summit.windSpeedKmh.rounded())
            let dalPart = w.valley.map { ", dal \(Int($0.temperatureC.rounded()))°C" } ?? ""
            return "\(area.n): \(cond), top \(topT)°C\(dalPart), wind \(wind) km/u, sneeuw 72u: \(w.freshSnow72hCm) cm."
        }
    }

    struct HistoryLookupTool: Tool {
        let name = "lookupSkiHistory"
        let description = "Haalt echte samenvattingen op van opgenomen en geïmporteerde skidagen (snelheid, afstand, hoogtemeters, seizoenen)."
        let context: MountainQuestionContext

        @Generable
        struct Arguments {}

        func call(arguments: Arguments) async throws -> String {
            let days = context.daySummaries.sorted { $0.date > $1.date }
            guard !days.isEmpty else { return "Geen opgeslagen skidagen." }
            let fastest = days.max(by: { $0.topSpeed < $1.topSpeed })!
            let longest = days.max(by: { $0.displayMeters < $1.displayMeters })!
            let avgKm = (days.reduce(0.0) { $0 + $1.displayMeters } / Double(days.count)) / 1000.0
            let latest = days.first!
            let latestPlace = MountainLocalPlanner.resolvedDayPlace(latest, areaNamesById: context.areaNamesById)
            return String(
                format: "%d skidagen; gemiddeld %@ km/dag; snelste: %@ op %@; langste: %@ op %@; laatste: %@ (%@).",
                days.count,
                DutchDistance.number(avgKm, decimals: 1),
                TrackAnalyzer.formatKmh(fastest.topSpeed),
                fastest.date,
                TrackAnalyzer.formatDistance(longest.displayMeters),
                longest.date,
                latest.date,
                latestPlace.isEmpty ? "onbekend gebied" : latestPlace
            )
        }
    }

    // MARK: - Streaming uitvoering

    static func answerIfAvailable(
        query: String,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?,
        onPartial: (@Sendable (SkiGenUICanvas) async -> Void)?,
        modelDone: @Sendable () -> Void
    ) async -> SkiGenUICanvas? {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return nil }
        guard model.supportsLocale() else { return nil }

        let tools: [any Tool] = [
            RunsLookupTool(context: context),
            PlacesLookupTool(context: context),
            WeatherLookupTool(context: context),
            HistoryLookupTool(context: context),
        ]

        let areaInfo = context.activeArea.map { "Geopend skigebied: \($0.n) (\($0.runs.count) categorieën, \(context.runs.count) pistes, \(context.lifts.count) liften)." }
            ?? "Er is momenteel geen skigebied geopend."
        let historyInfo = context.daySummaries.isEmpty
            ? "Geen opgeslagen skidagen."
            : "\(context.daySummaries.count) opgeslagen skidagen beschikbaar."

        let instructions = """
        Je bent de bergplanner van de Skikaart-app. Antwoord altijd beknopt in natuurlijk Nederlands.
        Gebruik uitsluitend gegevens die je via de tools ophaalt; verzin nooit zelf pistenamen, hoogtes, hutten of tijden.
        \(areaInfo) \(historyInfo)
        Kies precies het best passende primaryBlock voor de vraag en houd headline en detail kort.
        """

        let session = LanguageModelSession(tools: tools, instructions: instructions)

        do {
            let stream = session.streamResponse(to: query, generating: GeneratedMountainPlan.self)
            var lastPartial: GeneratedMountainPlan.PartiallyGenerated?
            var lastStreamedHeadline = ""

            for try await snapshot in stream {
                if Task.isCancelled { return nil }
                let partial = snapshot.content
                lastPartial = partial

                let headline = (partial.headline ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = partial.detail?.trimmingCharacters(in: .whitespacesAndNewlines)
                if !headline.isEmpty && headline != lastStreamedHeadline {
                    lastStreamedHeadline = headline
                    if let onPartial {
                        let partialCanvas = SkiGenUICanvas(
                            query: query,
                            blocks: [
                                .summary(
                                    id: "summary",
                                    headline: headline,
                                    detail: detail?.isEmpty == true ? nil : detail,
                                    originNotice: nil
                                ),
                            ],
                            followUps: [],
                            isStreaming: true,
                            engineSource: .foundationModels
                        )
                        await onPartial(partialCanvas)
                    }
                }
            }

            guard let finalPartial = lastPartial else { return nil }
            let headline = (finalPartial.headline ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !headline.isEmpty else { return nil }
            modelDone()

            return await buildVerifiedCanvas(
                from: finalPartial,
                query: query,
                context: context,
                routePlanner: routePlanner
            )
        } catch {
            return nil
        }
    }

    // MARK: - Geverifieerde opbouw van native SkiGenUIBlocks uit het AI-plan

    private static func buildVerifiedCanvas(
        from partial: GeneratedMountainPlan.PartiallyGenerated,
        query: String,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?
    ) async -> SkiGenUICanvas {
        let headline = (partial.headline ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDetail = (partial.detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let detail: String? = rawDetail.isEmpty ? nil : rawDetail
        let blockKind = (partial.primaryBlock ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let focusName = (partial.focusName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let onlyUnskied = partial.onlyUnskied ?? false
        let diffRaw = (partial.difficulty ?? "all").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let placeCat = MountainPlaceCategory(rawValue: (partial.placeCategory ?? "food").lowercased()) ?? .food

        let diffFilter: MountainDifficultyFilter = {
            switch diffRaw {
            case "easy", "easystrict": return .easy
            case "intermediate": return .intermediate
            case "advanced": return .advanced
            default: return .all
            }
        }()

        let routeMax: MaxDifficulty = {
            switch diffRaw {
            case "easystrict": return .easyStrict
            case "easy": return .easy
            case "intermediate": return .intermediate
            default: return MountainLocalPlanner.parseRouteDifficulty(
                from: MountainLocalPlanner.normalize(query),
                convention: context.activeArea?.rc ?? .europe
            )
            }
        }()

        // Delegatie naar lokale geverifieerde data-opbouw, maar mét de natuurlijke AI-kopregel en -toelichting!
        let syntheticQuery: String
        let directIntent: MountainDirectIntent?

        switch blockKind {
        case "historyspeed":
            syntheticQuery = focusName.isEmpty ? "Wat was mijn snelste afdaling?" : "Snelste afdaling \(focusName)"
            directIntent = focusName.isEmpty ? .fastestSkiDay : nil
        case "historybest":
            syntheticQuery = focusName.isEmpty ? "Wat was mijn beste skidag?" : "Beste skidag \(focusName)"
            directIntent = focusName.isEmpty ? .bestSkiDay : nil
        case "historycompare":
            syntheticQuery = focusName.isEmpty ? "Vergelijk mijn laatste skidag met het gemiddelde" : "Vergelijk \(focusName) met mijn gemiddelde skidag"
            directIntent = nil
        case "historyseasons":
            syntheticQuery = focusName.isEmpty ? "Geef mijn seizoensoverzicht" : "Seizoensoverzicht \(focusName)"
            directIntent = focusName.isEmpty ? .seasonOverview : nil
        case "weather":
            syntheticQuery = query
            directIntent = .weatherNow
        case "routetovalley":
            syntheticQuery = routeMax == .easyStrict
                ? "Alleen blauw terug naar het dal"
                : (routeMax == .intermediate ? "Zonder zwart terug naar het dal" : "Terug naar het dal")
            directIntent = routeMax == .all ? .routeToValley : nil
        case "routetoplace":
            let prefix = routeMax == .easyStrict ? "Alleen blauwe route naar " : (routeMax == .easy ? "Blauwe route naar " : "Route naar ")
            syntheticQuery = prefix + (focusName.isEmpty ? placeCat.dutchTitle : focusName)
            directIntent = nil
        case "places":
            syntheticQuery = focusName.isEmpty ? placeCat.dutchTitle : "\(placeCat.dutchTitle) \(focusName)"
            directIntent = (placeCat == .food && focusName.isEmpty) ? .nearbyFood : (placeCat == .views && focusName.isEmpty ? .viewpoints : nil)
        case "lifts":
            syntheticQuery = focusName.isEmpty ? "Liften" : "Liften \(focusName)"
            directIntent = nil
        case "runs":
            let unskiedPart = onlyUnskied ? "nog niet geskied " : ""
            let diffPart: String = {
                switch diffFilter {
                case .easy: return "blauwe pistes"
                case .intermediate: return "rode pistes"
                case .advanced: return "zwarte pistes"
                case .all: return "pistes"
                }
            }()
            syntheticQuery = "\(unskiedPart)\(diffPart) \(focusName)".trimmingCharacters(in: .whitespaces)
            directIntent = nil
        default:
            syntheticQuery = query
            directIntent = nil
        }

        let grounded = await MountainLocalPlanner.answer(
            query: syntheticQuery,
            directIntent: directIntent,
            context: context,
            routePlanner: routePlanner
        )

        // Vervang alleen de eerste summary-kop/tekst door het vloeiende AI-antwoord, maar behoud
        // exacte originNotice en 100% geverifieerde data-blokken.
        var mergedBlocks = grounded.blocks
        if let first = mergedBlocks.first, case let .summary(id, _, _, originNotice) = first {
            mergedBlocks[0] = .summary(
                id: id,
                headline: headline,
                detail: detail,
                originNotice: originNotice
            )
        }

        // Combineer AI-vervolgsuggesties (indien kort en schoon) met geverifieerde fallback-chips.
        var followUps: [SkiGenUISuggestion] = []
        if let labels = partial.followUpLabels {
            for (idx, raw) in labels.prefix(2).enumerated() {
                let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard clean.count >= 3 && clean.count <= 34 else { continue }
                followUps.append(
                    SkiGenUISuggestion(
                        id: "ai.fu.\(idx)",
                        title: clean,
                        systemImage: "arrow.turn.down.right",
                        query: clean,
                        directIntent: nil
                    )
                )
            }
        }
        for fallbackChip in grounded.followUps where followUps.count < 3 {
            if !followUps.contains(where: { $0.title.caseInsensitiveCompare(fallbackChip.title) == .orderedSame }) {
                followUps.append(fallbackChip)
            }
        }

        return SkiGenUICanvas(
            query: query,
            blocks: mergedBlocks,
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .foundationModels
        )
    }
}
#endif

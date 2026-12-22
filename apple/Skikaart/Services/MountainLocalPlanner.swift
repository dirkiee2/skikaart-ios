import Foundation

/// Categoriefilter voor plekken in zowel de lokale planner als de `FoundationModels`-tools.
public enum MountainPlaceCategory: String, Sendable, Equatable, CaseIterable {
    case food
    case views
    case practical
    case services
    case onSlope
    case all

    public var dutchTitle: String {
        switch self {
        case .food: return "Berghutten & restaurants"
        case .views: return "Uitzichtpunten & toppen"
        case .practical: return "WC, EHBO & schuilhutten"
        case .services: return "Parkeren, bus & verhuur"
        case .onSlope: return "Plekken op de piste"
        case .all: return "Plekken in de buurt"
        }
    }

    public func matches(_ poi: Poi) -> Bool {
        switch self {
        case .food:
            return ["restaurant", "hut", "cafe", "bar"].contains(poi.kind)
        case .views:
            return ["viewpoint", "peak"].contains(poi.kind)
        case .practical:
            return ["toilets", "medical", "shelter"].contains(poi.kind)
        case .services:
            return ["parking", "shop", "bus", "info", "atm"].contains(poi.kind)
        case .onSlope:
            return poi.onSlope == true && poi.kind != "station"
        case .all:
            return poi.kind != "station" && poi.kind != "lodging"
        }
    }
}

/// Piste-moeilijkheidsfilter voor "Vraag de berg".
public enum MountainDifficultyFilter: String, Sendable, Equatable, CaseIterable {
    case easy
    case intermediate
    case advanced
    case all

    public func matches(_ run: RunSummary) -> Bool {
        let diff = run.props.difficulty.lowercased()
        let label = run.difficultyLabel.lowercased()
        let color = run.color.lowercased()
        switch self {
        case .all:
            return true
        case .easy:
            return diff == "novice" || diff == "easy" || color == "blue" || color == "green"
                || label.contains("blauw") || label.contains("groen") || label.contains("makkelijk")
        case .intermediate:
            return diff == "intermediate" || color == "red" || label.contains("rood") || label.contains("gemiddeld")
        case .advanced:
            return diff == "advanced" || diff == "expert" || diff == "freeride"
                || color == "black" || label.contains("zwart") || label.contains("moeilijk")
        }
    }

    public func dutchPluralLabel(convention: RunConvention = .europe) -> String {
        switch self {
        case .all:
            return "pistes"
        case .easy:
            return convention == .europe ? "blauwe pistes" : "groene & makkelijke pistes"
        case .intermediate:
            return convention == .northAmerica ? "blauwe pistes" : "rode pistes"
        case .advanced:
            return "zwarte pistes"
        }
    }

    public var suggestedRouteMax: MaxDifficulty {
        switch self {
        case .easy: return .easy
        case .intermediate: return .intermediate
        case .advanced, .all: return .all
        }
    }
}

/// Snelle, deterministische lokale planner voor "Vraag de berg".
/// Draait in <50 ms op elk toestel (ook zonder Apple Intelligence en volledig offline) en levert tevens
/// de geverifieerde zoek-, filter- en geschiedenis-hulpfuncties voor de `FoundationModels`-tools.
public enum MountainLocalPlanner {

    // MARK: - Contextuele snelle chips

    /// Stelt 4–5 contextuele snelle chips samen op basis van geopend gebied, geskiede pistes en geschiedenis.
    public static func quickChips(for context: MountainQuestionContext) -> [MountainQuickChip] {
        var chips: [MountainQuickChip] = []

        if context.activeArea != nil {
            if !context.skiedRunKeys.isEmpty {
                chips.append(
                    MountainQuickChip(
                        id: "chip.unskied",
                        title: "Nog niet geskied",
                        systemImage: "checklist",
                        query: "Welke pistes heb ik nog niet geskied?",
                        intent: .unskiedRuns
                    )
                )
            } else {
                chips.append(
                    MountainQuickChip(
                        id: "chip.blue",
                        title: "Blauwe pistes",
                        systemImage: "figure.skiing.downhill",
                        query: "Welke blauwe pistes zijn hier mooi?",
                        intent: .blueRuns
                    )
                )
            }

            chips.append(
                MountainQuickChip(
                    id: "chip.food",
                    title: "Lunchhut dichtbij",
                    systemImage: "fork.knife",
                    query: "Waar is een lunchhut in de buurt?",
                    intent: .nearbyFood
                )
            )

            chips.append(
                MountainQuickChip(
                    id: "chip.valley",
                    title: "Terug naar dal",
                    systemImage: "arrow.down.right.circle",
                    query: "Hoe kom ik terug naar het dal?",
                    intent: .routeToValley
                )
            )

            chips.append(
                MountainQuickChip(
                    id: "chip.weather",
                    title: "Weer bovenop",
                    systemImage: "cloud.snow",
                    query: "Hoe is het weer bovenop de berg?",
                    intent: .weatherNow
                )
            )

            if !context.daySummaries.isEmpty {
                chips.append(
                    MountainQuickChip(
                        id: "chip.bestDay",
                        title: "Beste skidag",
                        systemImage: "trophy",
                        query: "Wat was mijn beste skidag?",
                        intent: .bestSkiDay
                    )
                )
            }
        } else if !context.daySummaries.isEmpty {
            chips.append(
                MountainQuickChip(
                    id: "chip.fastest",
                    title: "Snelste afdaling",
                    systemImage: "gauge.with.needle",
                    query: "Wat was mijn snelste afdaling?",
                    intent: .fastestSkiDay
                )
            )
            chips.append(
                MountainQuickChip(
                    id: "chip.bestDay",
                    title: "Beste skidag",
                    systemImage: "trophy",
                    query: "Wat was mijn beste skidag?",
                    intent: .bestSkiDay
                )
            )
            chips.append(
                MountainQuickChip(
                    id: "chip.seasons",
                    title: "Seizoensoverzicht",
                    systemImage: "calendar",
                    query: "Geef mijn seizoensoverzicht",
                    intent: .seasonOverview
                )
            )
        }

        return chips
    }

    // MARK: - Vraag-detectie & routing-beslissing

    private static let questionIndicators: [String] = [
        "welke", "waar", "hoe", "wat", "wanneer", "beste", "snelste", "langste", "kortste",
        "dichtbij", "dichtstbij", "lunch", "lunchen", "eten", "drinken", "hut", "hutten",
        "restaurant", "terug", "dal", "weer", "sneeuw", "wind", "temperatuur", "piste",
        "pistes", "blauw", "blauwe", "rood", "rode", "zwart", "zwarte", "groen", "groene",
        "nog niet", "geskied", "skidag", "skidagen", "seizoen", "seizoenen", "vergelijk",
        "gemiddeld", "gemiddelde", "zonder", "alleen", "route", "naar", "uitzicht",
        "lift", "liften", "parkeren", "wc", "toilet", "ehbo", "hoogtemeters", "records",
        "record", "top", "verwarmd", "kap", "kinder", "beginner", "makkelijk", "moeilijk",
    ]

    /// Bepaalt of een getypte zoekterm eruitziet als een natuurlijke vraag (waarvoor "Vraag de berg" aangeboden wordt).
    public static func looksLikeNaturalQuestion(_ rawQuery: String) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasSuffix("?") { return true }
        let normalized = normalize(trimmed)
        let words = normalized.split(separator: " ")
        if words.count >= 3 { return true }
        if words.count == 2 {
            return questionIndicators.contains { normalized.contains($0) }
        }
        // Enkele specifieke vraagwoorden die geen pistenaam/nummer zijn.
        let singleWordTriggers: Set<String> = [
            "weer", "sneeuw", "wind", "lunch", "lunchhut", "seizoen", "seizoenen",
            "records", "skidagen", "uitzicht", "ehbo", "parkeren",
        ]
        return singleWordTriggers.contains(normalized)
    }

    /// Bepaalt of we direct (<50 ms) lokaal mogen antwoorden zonder op een LLM-ronde te wachten.
    /// Vaste chips en korte, 100% eenduidige vragen lopen direct lokaal; rijkere vrije vragen gaan naar Apple `FoundationModels`.
    public static func shouldUseFastLocalPath(
        query: String,
        directIntent: MountainDirectIntent?
    ) -> Bool {
        if directIntent != nil { return true }
        let normalized = normalize(query)
        let words = normalized.split(separator: " ")
        // Korte, glasheldere vragen (<= 3 woorden) zonder meervoudige voorwaarden zijn sneller en preciezer lokaal.
        let hasMultiClause = normalized.contains(" en ")
            || normalized.contains(" maar ")
            || normalized.contains(" of ")
            || normalized.contains("vergelijk")
            || words.count >= 6
        if hasMultiClause {
            return false
        }
        if words.count <= 3 && questionIndicators.contains(where: { normalized.contains($0) }) {
            return true
        }
        return false
    }

    // MARK: - Hoofdingang lokale planner

    public static func answer(
        query: String,
        directIntent: MountainDirectIntent? = nil,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner? = nil
    ) async -> SkiGenUICanvas {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = normalize(trimmed)

        if let directIntent {
            return await answerDirectIntent(
                directIntent,
                query: trimmed,
                context: context,
                routePlanner: routePlanner
            )
        }

        // 1. Skidag- & seizoensgeschiedenis (werkt met én zonder geopend skigebied)
        if isHistoryQuery(normalized) {
            return answerHistory(query: trimmed, normalized: normalized, context: context)
        }

        // 2. Bergvragen vereisen een geopend skigebied
        guard context.activeArea != nil else {
            return answerNoActiveArea(query: trimmed, context: context)
        }

        // 3. Bergweer / sneeuw / wind
        if isWeatherQuery(normalized) {
            return answerWeather(query: trimmed, normalized: normalized, context: context)
        }

        // 4. Route naar dal / terug naar beneden
        if isValleyRouteQuery(normalized) {
            let maxDiff = parseRouteDifficulty(from: normalized, convention: context.activeArea?.rc ?? .europe)
            return await answerRouteToValley(
                query: trimmed,
                maxDifficulty: maxDiff,
                context: context,
                routePlanner: routePlanner
            )
        }

        // 5. Hutten / lunch / plekken (evt. met route + kleurvoorkeur!)
        if let placeCategory = detectPlaceCategory(from: normalized) {
            let wantsRoute = normalized.contains("route")
                || normalized.contains("naar")
                || normalized.contains("kom ik")
                || normalized.contains("piste")
                || parseDifficultyFilter(from: normalized) != .all
            let maxDiff = parseRouteDifficulty(from: normalized, convention: context.activeArea?.rc ?? .europe)
            return await answerPlaces(
                query: trimmed,
                category: placeCategory,
                wantsRoute: wantsRoute,
                maxDifficulty: maxDiff,
                context: context,
                routePlanner: routePlanner
            )
        }

        // 6. Liften (bijv. snelste/verwarmde/langste liften)
        if isLiftQuery(normalized) {
            return answerLifts(query: trimmed, normalized: normalized, context: context)
        }

        // 7. Route naar een specifiek genoemd punt/piste/lift/plek
        if normalized.contains("route") || normalized.contains("hoe kom ik") || normalized.contains("naar ") {
            return await answerNamedRoute(
                query: trimmed,
                normalized: normalized,
                context: context,
                routePlanner: routePlanner
            )
        }

        // 8. Pistes (nog niet geskied, kleur, langste, beginner, etc.)
        if isRunQuery(normalized) {
            return answerRuns(query: trimmed, normalized: normalized, context: context)
        }

        // 9. Algemene slimme vangnet-samenvatting met directe matches uit pistes, liften & plekken
        return answerGeneralOverview(query: trimmed, normalized: normalized, context: context)
    }

    // MARK: - Directe intenties (snelle chips & vervolg-chips)

    private static func answerDirectIntent(
        _ intent: MountainDirectIntent,
        query: String,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?
    ) async -> SkiGenUICanvas {
        switch intent {
        case .fastestSkiDay:
            return answerHistory(query: query, normalized: "snelste afdaling", context: context)
        case .bestSkiDay:
            return answerHistory(query: query, normalized: "beste skidag", context: context)
        case .seasonOverview:
            return answerHistory(query: query, normalized: "seizoensoverzicht", context: context)
        case .unskiedRuns:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return answerRuns(query: query, normalized: "nog niet geskied", context: context)
        case .blueRuns:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return answerRuns(query: query, normalized: "blauwe pistes", context: context)
        case .redRuns:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return answerRuns(query: query, normalized: "rode pistes", context: context)
        case .blackRuns:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return answerRuns(query: query, normalized: "zwarte pistes", context: context)
        case .nearbyFood:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return await answerPlaces(
                query: query,
                category: .food,
                wantsRoute: true,
                maxDifficulty: .all,
                context: context,
                routePlanner: routePlanner
            )
        case .viewpoints:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return await answerPlaces(
                query: query,
                category: .views,
                wantsRoute: false,
                maxDifficulty: .all,
                context: context,
                routePlanner: routePlanner
            )
        case .routeToValley:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return await answerRouteToValley(
                query: query,
                maxDifficulty: .all,
                context: context,
                routePlanner: routePlanner
            )
        case .weatherNow:
            guard context.activeArea != nil else { return answerNoActiveArea(query: query, context: context) }
            return answerWeather(query: query, normalized: "weer bovenop", context: context)
        }
    }

    // MARK: - Gedeelde domein-hulpfuncties (ook gebruikt door FoundationModels-tools)

    /// Bepaalt de vertrekpositie: GPS als gebruiker binnen (licht verruimde) bbox van het gebied is,
    /// anders kaartmidden binnen gebied of centrum van het skigebied met eerlijke melding.
    public static func resolveOrigin(in context: MountainQuestionContext) -> MountainOriginResolution? {
        guard let area = context.activeArea else { return nil }

        if let user = context.userCoordinate, isInsideArea(user, area: area) {
            return MountainOriginResolution(
                endpoint: RouteEndpoint(label: "Mijn locatie", lon: user.lon, lat: user.lat),
                isUserGPSInArea: true,
                fallbackNote: nil
            )
        }

        if let center = context.mapCenter, isInsideArea(center, area: area) {
            return MountainOriginResolution(
                endpoint: RouteEndpoint(label: "Kaartmidden", lon: center.lon, lat: center.lat),
                isUserGPSInArea: false,
                fallbackNote: "Startpunt: kaartmidden (je bent nu niet met GPS in \(area.n))."
            )
        }

        let fallbackCoord: GeoCoordinate?
        if area.p.count >= 2 {
            fallbackCoord = GeoCoordinate(lon: area.p[0], lat: area.p[1])
        } else if area.b.count == 4 {
            fallbackCoord = GeoCoordinate(lon: (area.b[0] + area.b[2]) / 2.0, lat: (area.b[1] + area.b[3]) / 2.0)
        } else if let firstLift = context.lifts.first, firstLift.midpoint.count >= 2 {
            fallbackCoord = GeoCoordinate(lon: firstLift.midpoint[0], lat: firstLift.midpoint[1])
        } else if let firstRun = context.runs.first, firstRun.midpoint.count >= 2 {
            fallbackCoord = GeoCoordinate(lon: firstRun.midpoint[0], lat: firstRun.midpoint[1])
        } else {
            fallbackCoord = nil
        }

        guard let coord = fallbackCoord else { return nil }
        return MountainOriginResolution(
            endpoint: RouteEndpoint(label: "Centrum \(area.n)", lon: coord.lon, lat: coord.lat),
            isUserGPSInArea: false,
            fallbackNote: "Startpunt: centrum \(area.n) (geen GPS in dit skigebied)."
        )
    }

    public static func isInsideArea(_ coord: GeoCoordinate, area: SkiArea, padDegrees: Double = 0.035) -> Bool {
        guard area.b.count == 4 else { return false }
        let west = area.b[0] - padDegrees
        let south = area.b[1] - padDegrees
        let east = area.b[2] + padDegrees
        let north = area.b[3] + padDegrees
        return coord.lon >= west && coord.lon <= east && coord.lat >= south && coord.lat <= north
    }

    /// Filtert en sorteert pistes geverifieerd uit `context.runs`.
    public static func filterRuns(
        in context: MountainQuestionContext,
        difficulty: MountainDifficultyFilter = .all,
        onlyUnskied: Bool = false,
        onlySkied: Bool = false,
        keyword: String? = nil,
        shortestFirst: Bool = false
    ) -> [RunSummary] {
        var list = context.runs
        if difficulty != .all {
            list = list.filter { difficulty.matches($0) }
        }
        if onlyUnskied {
            list = list.filter { !context.skiedRunKeys.contains($0.key) }
        } else if onlySkied {
            list = list.filter { context.skiedRunKeys.contains($0.key) }
        }
        if let keyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines), !keyword.isEmpty {
            let norm = normalize(keyword)
            let filtered = list.filter { run in
                normalize(run.props.name).contains(norm)
                    || normalize(run.props.ref).contains(norm)
                    || normalize(run.props.label).contains(norm)
            }
            if !filtered.isEmpty {
                list = filtered
            }
        }
        if shortestFirst {
            list.sort { $0.length < $1.length }
        } else {
            list.sort { $0.length > $1.length }
        }
        return list
    }

    /// Filtert liften uit `context.lifts`.
    public static func filterLifts(
        in context: MountainQuestionContext,
        heatedOrBubbleOnly: Bool = false,
        gondolaOnly: Bool = false,
        keyword: String? = nil
    ) -> [LiftSummary] {
        var list = context.lifts
        if heatedOrBubbleOnly {
            let comfort = list.filter { $0.props.heating || $0.props.bubble || $0.props.liftType == "gondola" || $0.props.liftType == "cable_car" }
            if !comfort.isEmpty { list = comfort }
        }
        if gondolaOnly {
            let gondolas = list.filter { ["gondola", "cable_car", "funicular", "mixed_lift"].contains($0.props.liftType) }
            if !gondolas.isEmpty { list = gondolas }
        }
        if let keyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines), !keyword.isEmpty {
            let norm = normalize(keyword)
            let filtered = list.filter {
                normalize($0.props.name).contains(norm)
                    || normalize($0.props.ref).contains(norm)
                    || normalize($0.typeLabel).contains(norm)
            }
            if !filtered.isEmpty { list = filtered }
        }
        list.sort { lhs, rhs in
            let lDur = lhs.props.durationMinutes ?? 0
            let rDur = rhs.props.durationMinutes ?? 0
            if lDur != rDur { return lDur > rDur }
            return lhs.props.name.localizedCaseInsensitiveCompare(rhs.props.name) == .orderedAscending
        }
        return list
    }

    /// Filtert en sorteert plekken op afstand vanaf `origin` (of op hoogte/on-slope als geen origin beschikbaar is).
    public static func filterPlaces(
        in context: MountainQuestionContext,
        category: MountainPlaceCategory = .all,
        keyword: String? = nil,
        origin: MountainOriginResolution? = nil
    ) -> [PlaceDistanceItem] {
        var candidates = context.pois.filter { category.matches($0) }
        if candidates.isEmpty && category == .food {
            candidates = context.pois.filter { $0.onSlope == true && $0.kind != "station" }
        }
        if let keyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines), !keyword.isEmpty {
            let norm = normalize(keyword)
            let named = candidates.filter {
                normalize($0.name).contains(norm) || normalize($0.near ?? "").contains(norm)
            }
            if !named.isEmpty {
                candidates = named
            }
        }

        let resolvedOrigin = origin ?? resolveOrigin(in: context)
        let items: [PlaceDistanceItem] = candidates.map { poi in
            let dist = resolvedOrigin.map {
                haversineMeters(
                    lon1: $0.endpoint.lon,
                    lat1: $0.endpoint.lat,
                    lon2: poi.lon,
                    lat2: poi.lat
                )
            }
            return PlaceDistanceItem(poi: poi, distanceMeters: dist)
        }

        return items.sorted { lhs, rhs in
            switch (lhs.distanceMeters, rhs.distanceMeters) {
            case let (l?, r?):
                // Lichte voorkeur voor plekken op de piste wanneer ze bijna even dichtbij zijn.
                let lScore = l - ((lhs.poi.onSlope == true) ? 120.0 : 0.0)
                let rScore = r - ((rhs.poi.onSlope == true) ? 120.0 : 0.0)
                return lScore < rScore
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.poi.name.localizedCaseInsensitiveCompare(rhs.poi.name) == .orderedAscending
            }
        }
    }

    /// Bepaalt het beste dalpunt/dalstation binnen het geopende gebied voor "Terug naar dal".
    public static func valleyTargetEndpoint(in context: MountainQuestionContext) -> RouteEndpoint? {
        guard let area = context.activeArea else { return nil }

        // 1. Laagst gelegen parkeerplaats, dalstation of bushalte met bekende hoogte.
        let valleyKinds: Set<String> = ["station", "parking", "bus"]
        let valleyPoisWithEle = context.pois
            .filter { valleyKinds.contains($0.kind) && $0.ele != nil }
            .sorted { ($0.ele ?? Int.max) < ($1.ele ?? Int.max) }
        if let lowest = valleyPoisWithEle.first {
            let label = lowest.name.isEmpty ? "Dalstation \(area.n)" : lowest.name
            return RouteEndpoint(label: label, lon: lowest.lon, lat: lowest.lat)
        }

        // 2. Laagst gelegen plek met bekende hoogte (bijv. restaurant/hut in het dal).
        let anyPoiWithEle = context.pois
            .filter { $0.ele != nil }
            .sorted { ($0.ele ?? Int.max) < ($1.ele ?? Int.max) }
        if let lowest = anyPoiWithEle.first {
            let label = lowest.name.isEmpty ? "Dal \(area.n)" : lowest.name
            return RouteEndpoint(label: label, lon: lowest.lon, lat: lowest.lat)
        }

        // 3. Dal-gondel of parkeerplaats zonder hoogte-tag.
        if let parking = context.pois.first(where: { $0.kind == "parking" || $0.kind == "bus" }) {
            return RouteEndpoint(label: parking.name.isEmpty ? "Dal \(area.n)" : parking.name, lon: parking.lon, lat: parking.lat)
        }

        // 4. Hoofdgondel of eerste lift in het gebied.
        if let gondola = context.lifts.first(where: { ["gondola", "cable_car", "funicular"].contains($0.props.liftType) && $0.midpoint.count >= 2 }) {
            let label = gondola.props.name.isEmpty ? "Dalstation \(area.n)" : gondola.props.name
            return RouteEndpoint(label: label, lon: gondola.midpoint[0], lat: gondola.midpoint[1])
        }
        if let lift = context.lifts.first(where: { $0.midpoint.count >= 2 }) {
            let label = lift.props.name.isEmpty ? "Dalstation \(area.n)" : lift.props.name
            return RouteEndpoint(label: label, lon: lift.midpoint[0], lat: lift.midpoint[1])
        }
        if let run = context.runs.first(where: { $0.midpoint.count >= 2 }) {
            let label = run.props.name.isEmpty ? "Dal \(area.n)" : run.props.name
            return RouteEndpoint(label: label, lon: run.midpoint[0], lat: run.midpoint[1])
        }
        return nil
    }

    // MARK: - Antwoord-bouwers per domein

    private static func answerRuns(
        query: String,
        normalized: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        let area = context.activeArea!
        let wordList = words(in: normalized)
        let difficulty = parseDifficultyFilter(from: normalized)
        let onlyUnskied = normalized.contains("nog niet")
            || normalized.contains("te doen")
            || containsAnyWord(["ongeskied", "ontbreken", "ontbrekende", "resterende"], in: wordList)
        let onlySkied = !onlyUnskied && (normalized.contains("al geskied") || containsAnyWord(["gedaan", "afgevinkt"], in: wordList))
        let shortestFirst = containsAnyWord(["kortste", "opwarm", "opwarmpiste", "opwarmpistes"], in: wordList)

        let matched = filterRuns(
            in: context,
            difficulty: difficulty,
            onlyUnskied: onlyUnskied,
            onlySkied: onlySkied,
            shortestFirst: shortestFirst
        )

        let topRuns = Array(matched.prefix(5))
        let diffLabel = difficulty.dutchPluralLabel(convention: area.rc)

        let headline: String
        let detail: String?
        if matched.isEmpty {
            if onlyUnskied && !context.runs.isEmpty {
                headline = "Alle \(diffLabel) in \(area.n) al geskied!"
                detail = "Je hebt \(context.skiedRunKeys.count) van de \(context.runs.count) pistes afgevinkt."
            } else {
                headline = "Geen passende \(diffLabel) gevonden in \(area.n)"
                detail = "Probeer een andere moeilijkheidsgraad of bekijk het volledige piste-overzicht."
            }
        } else if onlyUnskied {
            headline = "Nog \(matched.count) \(diffLabel) te doen in \(area.n)"
            let doneCount = context.runs.filter { difficulty.matches($0) && context.skiedRunKeys.contains($0.key) }.count
            detail = doneCount > 0 ? "Al \(doneCount) afgevinkt · langste suggesties eerst." : "Langste open suggesties eerst."
        } else if onlySkied {
            headline = "\(matched.count) geskiede \(diffLabel) in \(area.n)"
            detail = "Tik op een piste om direct op de kaart te openen."
        } else if shortestFirst {
            headline = "Korte opwarm-\(diffLabel) in \(area.n)"
            detail = "\(matched.count) pistes gevonden · kortste eerst."
        } else {
            headline = "\(matched.count) \(diffLabel) in \(area.n)"
            detail = "Langste pistes eerst · tik om op de kaart te tonen."
        }

        var blocks: [SkiGenUIBlock] = [
            .summary(id: "summary", headline: headline, detail: detail, originNotice: nil),
        ]
        if !topRuns.isEmpty {
            blocks.append(
                .runList(
                    id: "runs",
                    title: onlyUnskied ? "Nog te skiën" : "Pistes",
                    runs: topRuns,
                    skiedKeys: context.skiedRunKeys,
                    totalMatchingCount: matched.count
                )
            )
        }

        var followUps: [SkiGenUISuggestion] = []
        if difficulty != .easy {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.blue",
                    title: onlyUnskied ? "Alleen blauw nog te doen" : "Alleen blauw",
                    systemImage: "circle.fill",
                    query: onlyUnskied ? "Welke blauwe pistes heb ik nog niet geskied?" : "Welke blauwe pistes zijn hier mooi?",
                    directIntent: onlyUnskied ? nil : .blueRuns
                )
            )
        }
        if difficulty != .intermediate {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.red",
                    title: onlyUnskied ? "Rode nog te doen" : "Rode pistes",
                    systemImage: "square.fill",
                    query: onlyUnskied ? "Welke rode pistes heb ik nog niet geskied?" : "Welke rode pistes zijn hier mooi?",
                    directIntent: onlyUnskied ? nil : .redRuns
                )
            )
        }
        followUps.append(
            SkiGenUISuggestion(
                id: "fu.food",
                title: "Lunchhut dichtbij",
                systemImage: "fork.knife",
                query: "Waar is een lunchhut in de buurt?",
                directIntent: .nearbyFood
            )
        )

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerLifts(
        query: String,
        normalized: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        let area = context.activeArea!
        let comfort = normalized.contains("verwarm") || normalized.contains("kap") || normalized.contains("warm") || normalized.contains("comfort") || normalized.contains("wind")
        let gondola = normalized.contains("gondel") || normalized.contains("cabine")

        let matched = filterLifts(
            in: context,
            heatedOrBubbleOnly: comfort,
            gondolaOnly: gondola
        )
        let topLifts = Array(matched.prefix(5))

        let headline: String
        if comfort {
            headline = "\(matched.count) beschutte of verwarmde liften in \(area.n)"
        } else if gondola {
            headline = "\(matched.count) gondels & cabines in \(area.n)"
        } else {
            headline = "\(matched.count) liften in \(area.n)"
        }

        var blocks: [SkiGenUIBlock] = [
            .summary(
                id: "summary",
                headline: headline,
                detail: topLifts.isEmpty ? "Geen liften geladen voor dit gebied." : "Tik op een lift voor ritduur en locatie op de kaart.",
                originNotice: nil
            ),
        ]
        if !topLifts.isEmpty {
            blocks.append(
                .liftList(
                    id: "lifts",
                    title: "Liften",
                    lifts: topLifts,
                    totalMatchingCount: matched.count
                )
            )
        }

        let followUps = [
            SkiGenUISuggestion(id: "fu.weather", title: "Wind & weer bovenop", systemImage: "wind", query: "Hoe is de wind bovenop?", directIntent: .weatherNow),
            SkiGenUISuggestion(id: "fu.valley", title: "Terug naar dal", systemImage: "arrow.down.right.circle", query: "Hoe kom ik terug naar het dal?", directIntent: .routeToValley),
        ]

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: followUps,
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerPlaces(
        query: String,
        category: MountainPlaceCategory,
        wantsRoute: Bool,
        maxDifficulty: MaxDifficulty,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?
    ) async -> SkiGenUICanvas {
        let area = context.activeArea!
        let origin = resolveOrigin(in: context)
        let places = filterPlaces(in: context, category: category, origin: origin)
        let topPlaces = Array(places.prefix(5))

        var blocks: [SkiGenUIBlock] = []
        var plannedOutcome: RoutePlanOutcome?
        var plannedTarget: RouteEndpoint?

        if wantsRoute, let first = topPlaces.first, let origin, let routePlanner {
            let target = RouteEndpoint(label: first.poi.name, lon: first.poi.lon, lat: first.poi.lat)
            if let outcome = await routePlanner(origin.endpoint, target, maxDifficulty), outcome.ok {
                plannedOutcome = outcome
                plannedTarget = target
            }
        }

        let originNotice: MountainOriginNotice? = origin?.fallbackNote.map { note in
            MountainOriginNotice(
                message: note,
                adjustTarget: plannedTarget ?? topPlaces.first.map { RouteEndpoint(label: $0.poi.name, lon: $0.poi.lon, lat: $0.poi.lat) },
                adjustDifficulty: maxDifficulty
            )
        }

        let headline: String
        let detail: String?
        if topPlaces.isEmpty {
            headline = "Geen \(category.dutchTitle.lowercased()) gevonden in \(area.n)"
            detail = "Plekken worden geladen zodra de gebiedsgegevens beschikbaar zijn."
        } else if let first = topPlaces.first {
            if let dist = first.distanceMeters {
                headline = "\(first.poi.name) is het dichtstbij (\(formatShortDistance(dist)))"
            } else {
                headline = "\(topPlaces.count) \(category.dutchTitle.lowercased()) in \(area.n)"
            }
            detail = plannedOutcome != nil
                ? "Route direct berekend (\(difficultyPreferenceLabel(maxDifficulty, convention: area.rc).lowercased()))."
                : "Tik op een plek voor kaartweergave of directe route."
        } else {
            headline = category.dutchTitle
            detail = nil
        }

        blocks.append(.summary(id: "summary", headline: headline, detail: detail, originNotice: plannedOutcome == nil ? originNotice : nil))

        if let outcome = plannedOutcome, let target = plannedTarget, let origin {
            blocks.append(
                .routeAction(
                    id: "route.place",
                    title: "Route naar \(target.label)",
                    from: origin.endpoint,
                    to: target,
                    maxDifficulty: maxDifficulty,
                    outcome: outcome,
                    originNotice: originNotice
                )
            )
        }

        if !topPlaces.isEmpty {
            blocks.append(
                .placeList(
                    id: "places",
                    title: category.dutchTitle,
                    places: topPlaces,
                    showRouteButton: true,
                    routeDifficulty: maxDifficulty
                )
            )
        }

        var followUps: [SkiGenUISuggestion] = []
        if maxDifficulty != .easyStrict {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.easyFood",
                    title: "Alleen blauw ernaartoe",
                    systemImage: "circle.fill",
                    query: "Alleen blauwe piste naar \(category == .food ? "een lunchhut" : category.dutchTitle.lowercased())"
                )
            )
        }
        if category != .views {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.views",
                    title: "Uitzichtpunten",
                    systemImage: "binoculars.fill",
                    query: "Welke uitzichtpunten zijn in de buurt?",
                    directIntent: .viewpoints
                )
            )
        }
        followUps.append(
            SkiGenUISuggestion(
                id: "fu.valley",
                title: "Terug naar dal",
                systemImage: "arrow.down.right.circle",
                query: "Hoe kom ik terug naar het dal?",
                directIntent: .routeToValley
            )
        )

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerRouteToValley(
        query: String,
        maxDifficulty: MaxDifficulty,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?
    ) async -> SkiGenUICanvas {
        let area = context.activeArea!
        let origin = resolveOrigin(in: context)
        let target = valleyTargetEndpoint(in: context)

        var blocks: [SkiGenUIBlock] = []
        var outcome: RoutePlanOutcome?

        if let origin, let target, let routePlanner {
            outcome = await routePlanner(origin.endpoint, target, maxDifficulty)
        }

        let originNotice = origin?.fallbackNote.map { note in
            MountainOriginNotice(
                message: note,
                adjustTarget: target,
                adjustDifficulty: maxDifficulty
            )
        }

        if let outcome, outcome.ok, let origin, let target {
            let mins = max(1, Int(((outcome.result?.seconds ?? 0) / 60.0).rounded()))
            blocks.append(
                .summary(
                    id: "summary",
                    headline: "In ~\(mins) min terug naar \(target.label)",
                    detail: "Voorkeur: \(difficultyPreferenceLabel(maxDifficulty, convention: area.rc)).",
                    originNotice: nil
                )
            )
            blocks.append(
                .routeAction(
                    id: "route.valley",
                    title: "Dalroute",
                    from: origin.endpoint,
                    to: target,
                    maxDifficulty: maxDifficulty,
                    outcome: outcome,
                    originNotice: originNotice
                )
            )
        } else {
            let targetLabel = target?.label ?? "het dal van \(area.n)"
            blocks.append(
                .summary(
                    id: "summary",
                    headline: "Route naar \(targetLabel) klaarzetten",
                    detail: "Kies je precieze vertrekpunt op de kaart of in de routeplanner om de snelste dalroute te berekenen.",
                    originNotice: MountainOriginNotice(
                        message: origin?.fallbackNote ?? "Stel je startpunt in voor een nauwkeurige dalroute.",
                        adjustTarget: target,
                        adjustDifficulty: maxDifficulty
                    )
                )
            )
            let fallbackRuns = Array(filterRuns(in: context, difficulty: maxDifficulty == .easy || maxDifficulty == .easyStrict ? .easy : .all).prefix(4))
            if !fallbackRuns.isEmpty {
                blocks.append(
                    .runList(
                        id: "runs.valley",
                        title: "Langste afdalingen in \(area.n)",
                        runs: fallbackRuns,
                        skiedKeys: context.skiedRunKeys,
                        totalMatchingCount: fallbackRuns.count
                    )
                )
            }
        }

        var followUps: [SkiGenUISuggestion] = []
        if maxDifficulty != .intermediate {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.noBlack",
                    title: "Zonder zwart naar dal",
                    systemImage: "shield.checkered",
                    query: "Hoe kom ik zonder zwart terug naar het dal?"
                )
            )
        }
        if maxDifficulty != .easyStrict {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.onlyBlue",
                    title: "Alleen blauw naar dal",
                    systemImage: "circle.fill",
                    query: "Alleen blauw terug naar het dal"
                )
            )
        }
        followUps.append(
            SkiGenUISuggestion(
                id: "fu.weather",
                title: "Weer & wind",
                systemImage: "cloud.snow",
                query: "Hoe is het weer bovenop?",
                directIntent: .weatherNow
            )
        )

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerNamedRoute(
        query: String,
        normalized: String,
        context: MountainQuestionContext,
        routePlanner: MountainRoutePlanner?
    ) async -> SkiGenUICanvas {
        let area = context.activeArea!
        let maxDiff = parseRouteDifficulty(from: normalized, convention: area.rc)
        let origin = resolveOrigin(in: context)

        // Zoek genoemde bestemming in plekken, liften of pistes.
        let target: RouteEndpoint? = findMentionedDestination(in: normalized, context: context)
            ?? valleyTargetEndpoint(in: context)

        guard let origin, let target else {
            return answerRuns(query: query, normalized: normalized, context: context)
        }

        let originNotice = origin.fallbackNote.map { note in
            MountainOriginNotice(message: note, adjustTarget: target, adjustDifficulty: maxDiff)
        }

        if let routePlanner, let outcome = await routePlanner(origin.endpoint, target, maxDiff), outcome.ok {
            let mins = max(1, Int(((outcome.result?.seconds ?? 0) / 60.0).rounded()))
            return SkiGenUICanvas(
                query: query,
                blocks: [
                    .summary(
                        id: "summary",
                        headline: "Route naar \(target.label) (~\(mins) min)",
                        detail: "Voorkeur: \(difficultyPreferenceLabel(maxDiff, convention: area.rc)).",
                        originNotice: nil
                    ),
                    .routeAction(
                        id: "route.named",
                        title: "Route naar \(target.label)",
                        from: origin.endpoint,
                        to: target,
                        maxDifficulty: maxDiff,
                        outcome: outcome,
                        originNotice: originNotice
                    ),
                ],
                followUps: [
                    SkiGenUISuggestion(id: "fu.easy", title: "Makkelijkere route", systemImage: "circle.fill", query: "Alleen blauw naar \(target.label)"),
                    SkiGenUISuggestion(id: "fu.valley", title: "Terug naar dal", systemImage: "arrow.down.right.circle", query: "Hoe kom ik terug naar het dal?", directIntent: .routeToValley),
                ],
                isStreaming: false,
                engineSource: .localDeterministic
            )
        }

        return SkiGenUICanvas(
            query: query,
            blocks: [
                .summary(
                    id: "summary",
                    headline: "Bestemming gevonden: \(target.label)",
                    detail: "Tik op 'Wijzig startpunt' om je vertrekplek te kiezen en de route te berekenen.",
                    originNotice: MountainOriginNotice(
                        message: origin.fallbackNote ?? "Geen directe route vanaf dit punt gevonden.",
                        adjustTarget: target,
                        adjustDifficulty: maxDiff
                    )
                ),
            ],
            followUps: [
                SkiGenUISuggestion(id: "fu.food", title: "Lunchhut dichtbij", systemImage: "fork.knife", query: "Waar is een lunchhut in de buurt?", directIntent: .nearbyFood),
                SkiGenUISuggestion(id: "fu.valley", title: "Terug naar dal", systemImage: "arrow.down.right.circle", query: "Hoe kom ik terug naar het dal?", directIntent: .routeToValley),
            ],
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerWeather(
        query: String,
        normalized: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        let area = context.activeArea!
        guard let weather = context.activeWeather else {
            return SkiGenUICanvas(
                query: query,
                blocks: [
                    .summary(
                        id: "summary",
                        headline: "Geen actueel bergweer geladen voor \(area.n)",
                        detail: "Open het weeroverzicht zodra je bereik hebt om temperatuur, wind en sneeuwval op te halen.",
                        originNotice: nil
                    ),
                ],
                followUps: [
                    SkiGenUISuggestion(id: "fu.blue", title: "Blauwe pistes", systemImage: "figure.skiing.downhill", query: "Welke blauwe pistes zijn hier mooi?", directIntent: .blueRuns),
                    SkiGenUISuggestion(id: "fu.food", title: "Lunchhut dichtbij", systemImage: "fork.knife", query: "Waar is een lunchhut in de buurt?", directIntent: .nearbyFood),
                ],
                isStreaming: false,
                engineSource: .localDeterministic
            )
        }

        let topTemp = Int(weather.summit.temperatureC.rounded())
        let wind = Int(weather.summit.windSpeedKmh.rounded())
        let condition = WMOWeather.label(for: weather.summit.weatherCode)

        let headline: String
        let focusNote: String?
        if normalized.contains("wind") {
            headline = "Wind op de top: \(wind) km/u (\(area.n))"
            focusNote = wind >= 40
                ? "Stevige wind bovenop — kies liever beschutte liften of lager gelegen pistes."
                : "Rustige tot matige wind op de top."
        } else if normalized.contains("sneeuw") {
            if weather.freshSnow72hCm > 0 {
                headline = "+\(weather.freshSnow72hCm) cm verse sneeuw verwacht (72u)"
            } else if let depth = weather.summit.snowDepthCm, depth > 0 {
                headline = "\(depth) cm sneeuwhoogte op de top van \(area.n)"
            } else {
                headline = "Geen verse sneeuw in de komende 72 uur"
            }
            focusNote = "\(condition) · top \(topTemp)°C."
        } else {
            headline = "\(condition) en \(topTemp)°C op de top van \(area.n)"
            focusNote = weather.freshSnow72hCm >= 2
                ? "Er wordt \(weather.freshSnow72hCm) cm verse sneeuw verwacht in 72u."
                : nil
        }

        var followUps: [SkiGenUISuggestion] = []
        if wind >= 35 {
            followUps.append(
                SkiGenUISuggestion(
                    id: "fu.comfortLifts",
                    title: "Beschutte liften",
                    systemImage: "cablecar.fill",
                    query: "Welke verwarmde of beschutte liften zijn er?"
                )
            )
        }
        followUps.append(
            SkiGenUISuggestion(
                id: "fu.food",
                title: "Lunchhut dichtbij",
                systemImage: "fork.knife",
                query: "Waar is een lunchhut in de buurt?",
                directIntent: .nearbyFood
            )
        )
        followUps.append(
            SkiGenUISuggestion(
                id: "fu.valley",
                title: "Terug naar dal",
                systemImage: "arrow.down.right.circle",
                query: "Hoe kom ik terug naar het dal?",
                directIntent: .routeToValley
            )
        )

        return SkiGenUICanvas(
            query: query,
            blocks: [
                .summary(id: "summary", headline: headline, detail: focusNote, originNotice: nil),
                .weather(id: "weather", areaName: area.n, snapshot: weather, focusNote: focusNote),
            ],
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerHistory(
        query: String,
        normalized: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        let allDays = context.daySummaries.sorted { $0.date > $1.date }
        guard !allDays.isEmpty else {
            return SkiGenUICanvas(
                query: query,
                blocks: [
                    .summary(
                        id: "summary",
                        headline: "Nog geen skidagen opgeslagen",
                        detail: "Start een skidag-opname of importeer een FIT-, Slopes- of GPX-bestand in het tabblad Skidag.",
                        originNotice: nil
                    ),
                ],
                followUps: context.activeArea != nil
                    ? [SkiGenUISuggestion(id: "fu.blue", title: "Blauwe pistes", systemImage: "figure.skiing.downhill", query: "Welke blauwe pistes zijn hier mooi?", directIntent: .blueRuns)]
                    : [],
                isStreaming: false,
                engineSource: .localDeterministic
            )
        }

        // Optionele filter op seizoen (bijv. "2025/2026" of "2026") of op gebiedsnaam (bijv. "gerlos")
        var filteredDays = allDays
        if let seasonFilter = extractSeasonFilter(from: normalized) {
            let matchingSeason = allDays.filter {
                let s = TrackAnalyzer.seasonKey(for: $0.date).id
                return s == seasonFilter || $0.date.hasPrefix(seasonFilter)
            }
            if !matchingSeason.isEmpty {
                filteredDays = matchingSeason
            }
        } else {
            let locationMatched = allDays.filter { day in
                let place = resolvedDayPlace(day, areaNamesById: context.areaNamesById)
                return !place.isEmpty && normalized.contains(normalize(place))
            }
            if !locationMatched.isEmpty {
                filteredDays = locationMatched
            }
        }

        let avgMeters = allDays.reduce(0.0) { $0 + $1.displayMeters } / Double(allDays.count)
        let avgVertical = allDays.reduce(0.0) { $0 + $1.vertical } / Double(allDays.count)
        let avgRuns = Double(allDays.reduce(0) { $0 + $1.runCount }) / Double(allDays.count)

        let summaryMap = Dictionary(uniqueKeysWithValues: filteredDays.map { ($0.date, $0) })
        let seasons = TrackAnalyzer.groupBySeason(dates: filteredDays.map(\.date), summaries: summaryMap)

        let wantsSpeed = normalized.contains("snelst") || normalized.contains("topsnelheid") || normalized.contains("hardst") || normalized.contains("km/u")
        let wantsVertical = normalized.contains("hoogtemeter") || normalized.contains("meeste meter") || normalized.contains("vertical")
        let wantsCompare = normalized.contains("vergelijk") || normalized.contains("gemiddeld")
        let wantsSeason = normalized.contains("seizoen") || normalized.contains("overzicht") || normalized.contains("totaal")

        var blocks: [SkiGenUIBlock] = []
        var highlightItems: [SkiDayHighlightItem] = []

        if wantsCompare {
            let focusDay = findMentionedDay(in: normalized, days: filteredDays) ?? filteredDays.first!
            let place = resolvedDayPlace(focusDay, areaNamesById: context.areaNamesById)
            let kmDiff = (focusDay.displayMeters - avgMeters) / 1000.0
            let kmSign = kmDiff >= 0 ? "+" : ""
            let vertDiff = Int((focusDay.vertical - avgVertical).rounded())
            let vertSign = vertDiff >= 0 ? "+" : ""
            let titleDate = formatDutchDate(focusDay.date)

            let headline = "\(titleDate)\(place.isEmpty ? "" : " (\(place))") vs. je gemiddelde"
            let detail = String(
                format: "%@%@ km afstand · %@%d m hoogteverschil t.o.v. gemiddeld (%d skidagen).",
                kmSign, DutchDistance.number(kmDiff, decimals: 1), vertSign, vertDiff, allDays.count
            )
            blocks.append(.summary(id: "summary", headline: headline, detail: detail, originNotice: nil))

            highlightItems.append(
                SkiDayHighlightItem(
                    id: "day.\(focusDay.date)",
                    date: focusDay.date,
                    title: place.isEmpty ? titleDate : "\(titleDate) · \(place)",
                    subtitle: formatDayMetrics(focusDay),
                    badge: "\(kmSign)\(DutchDistance.number(kmDiff, decimals: 1)) km",
                    summary: focusDay
                )
            )
            blocks.append(.skiDayHighlights(id: "days.compare", title: "Uitgelichte skidag", items: highlightItems))
            blocks.append(
                .seasonSummary(
                    id: "seasons.compare",
                    title: "Gemiddelde & seizoenen",
                    seasons: Array(seasons.prefix(3)),
                    averageDayMeters: avgMeters,
                    averageDayVertical: avgVertical,
                    averageDayRuns: avgRuns
                )
            )
        } else if wantsSpeed {
            let sorted = filteredDays.sorted { $0.topSpeed > $1.topSpeed }
            let top = sorted.first!
            let place = resolvedDayPlace(top, areaNamesById: context.areaNamesById)
            let speedStr = TrackAnalyzer.formatKmh(top.topSpeed)
            blocks.append(
                .summary(
                    id: "summary",
                    headline: "Snelste dag: \(speedStr) op \(formatDutchDate(top.date))",
                    detail: place.isEmpty ? "Tik op een dag om het snelheidsverloop en de replay te openen." : "In \(place) · tik om het snelheidsverloop en de replay te openen.",
                    originNotice: nil
                )
            )
            highlightItems = sorted.prefix(4).enumerated().map { idx, day in
                let p = resolvedDayPlace(day, areaNamesById: context.areaNamesById)
                return SkiDayHighlightItem(
                    id: "speed.\(day.date)",
                    date: day.date,
                    title: p.isEmpty ? formatDutchDate(day.date) : "\(formatDutchDate(day.date)) · \(p)",
                    subtitle: formatDayMetrics(day),
                    badge: idx == 0 ? "Record · \(TrackAnalyzer.formatKmh(day.topSpeed))" : TrackAnalyzer.formatKmh(day.topSpeed),
                    summary: day
                )
            }
            blocks.append(.skiDayHighlights(id: "days.speed", title: "Snelste skidagen", items: highlightItems))
        } else if wantsSeason {
            let totalKm = filteredDays.reduce(0.0) { $0 + $1.displayMeters } / 1000.0
            let totalVert = Int(filteredDays.reduce(0.0) { $0 + $1.vertical }.rounded())
            blocks.append(
                .summary(
                    id: "summary",
                    headline: "\(filteredDays.count) skidagen over \(seasons.count) \(seasons.count == 1 ? "seizoen" : "seizoenen")",
                    detail: "Totaal \(DutchDistance.number(totalKm, decimals: 1)) km geskied en \(DutchDistance.number(Double(totalVert), decimals: 0)) hoogtemeters.",
                    originNotice: nil
                )
            )
            blocks.append(
                .seasonSummary(
                    id: "seasons",
                    title: "Seizoensoverzicht",
                    seasons: Array(seasons.prefix(5)),
                    averageDayMeters: avgMeters,
                    averageDayVertical: avgVertical,
                    averageDayRuns: avgRuns
                )
            )
            let recent = filteredDays.prefix(3).map { day in
                let p = resolvedDayPlace(day, areaNamesById: context.areaNamesById)
                return SkiDayHighlightItem(
                    id: "recent.\(day.date)",
                    date: day.date,
                    title: p.isEmpty ? formatDutchDate(day.date) : "\(formatDutchDate(day.date)) · \(p)",
                    subtitle: formatDayMetrics(day),
                    badge: nil,
                    summary: day
                )
            }
            if !recent.isEmpty {
                blocks.append(.skiDayHighlights(id: "days.recent", title: "Recente skidagen", items: recent))
            }
        } else {
            // Beste / langste skidag (op afstand of hoogtemeters)
            let sorted = filteredDays.sorted { lhs, rhs in
                if wantsVertical {
                    return lhs.vertical > rhs.vertical
                }
                if abs(lhs.displayMeters - rhs.displayMeters) > 100 {
                    return lhs.displayMeters > rhs.displayMeters
                }
                return lhs.vertical > rhs.vertical
            }
            let best = sorted.first!
            let place = resolvedDayPlace(best, areaNamesById: context.areaNamesById)
            let headlineMetric = wantsVertical
                ? "\(Int(best.vertical.rounded())) m hoogteverschil"
                : TrackAnalyzer.formatDistance(best.displayMeters)

            blocks.append(
                .summary(
                    id: "summary",
                    headline: "Beste skidag: \(headlineMetric) op \(formatDutchDate(best.date))",
                    detail: place.isEmpty ? "Tik op een skidag voor de interactieve kaart en replay." : "In \(place) · tik voor de interactieve kaart en replay.",
                    originNotice: nil
                )
            )
            highlightItems = sorted.prefix(4).enumerated().map { idx, day in
                let p = resolvedDayPlace(day, areaNamesById: context.areaNamesById)
                let badge = idx == 0
                    ? "Beste"
                    : (wantsVertical ? "\(Int(day.vertical.rounded())) m ↓" : TrackAnalyzer.formatDistance(day.displayMeters))
                return SkiDayHighlightItem(
                    id: "best.\(day.date)",
                    date: day.date,
                    title: p.isEmpty ? formatDutchDate(day.date) : "\(formatDutchDate(day.date)) · \(p)",
                    subtitle: formatDayMetrics(day),
                    badge: badge,
                    summary: day
                )
            }
            blocks.append(.skiDayHighlights(id: "days.best", title: "Top skidagen", items: highlightItems))
        }

        var followUps: [SkiGenUISuggestion] = []
        if !wantsSpeed {
            followUps.append(
                SkiGenUISuggestion(id: "fu.speed", title: "Snelste afdaling", systemImage: "gauge.with.needle", query: "Wat was mijn snelste afdaling?", directIntent: .fastestSkiDay)
            )
        }
        if !wantsCompare {
            followUps.append(
                SkiGenUISuggestion(id: "fu.compare", title: "Vergelijk met gemiddelde", systemImage: "chart.bar", query: "Vergelijk mijn laatste skidag met het gemiddelde")
            )
        }
        if !wantsSeason {
            followUps.append(
                SkiGenUISuggestion(id: "fu.seasons", title: "Seizoensoverzicht", systemImage: "calendar", query: "Geef mijn seizoensoverzicht", directIntent: .seasonOverview)
            )
        }

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: Array(followUps.prefix(3)),
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerNoActiveArea(
        query: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        var blocks: [SkiGenUIBlock] = [
            .summary(
                id: "summary",
                headline: "Open eerst een skigebied",
                detail: "Kies hieronder een gebied om pistes, hutten, weer of routes te bekijken.",
                originNotice: nil
            ),
        ]
        if !context.suggestedAreas.isEmpty {
            blocks.append(
                .areaList(
                    id: "areas",
                    title: "Skigebieden",
                    areas: Array(context.suggestedAreas.prefix(5))
                )
            )
        }

        var followUps: [SkiGenUISuggestion] = []
        if !context.daySummaries.isEmpty {
            followUps.append(
                SkiGenUISuggestion(id: "fu.bestDay", title: "Mijn beste skidag", systemImage: "trophy", query: "Wat was mijn beste skidag?", directIntent: .bestSkiDay)
            )
            followUps.append(
                SkiGenUISuggestion(id: "fu.seasons", title: "Seizoensoverzicht", systemImage: "calendar", query: "Geef mijn seizoensoverzicht", directIntent: .seasonOverview)
            )
        }

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: followUps,
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    private static func answerGeneralOverview(
        query: String,
        normalized: String,
        context: MountainQuestionContext
    ) -> SkiGenUICanvas {
        let area = context.activeArea!
        let runs = Array(filterRuns(in: context, keyword: query).prefix(4))
        let places = Array(filterPlaces(in: context, category: .all, keyword: query).prefix(3))
        let lifts = Array(filterLifts(in: context, keyword: query).prefix(3))

        var blocks: [SkiGenUIBlock] = [
            .summary(
                id: "summary",
                headline: "Overzicht voor \(area.n)",
                detail: "\(context.runs.count) pistes · \(context.lifts.count) liften\(context.skiedRunKeys.isEmpty ? "" : " · \(context.skiedRunKeys.count) geskied").",
                originNotice: nil
            ),
        ]

        if !runs.isEmpty {
            blocks.append(.runList(id: "runs.gen", title: "Pistes", runs: runs, skiedKeys: context.skiedRunKeys, totalMatchingCount: runs.count))
        }
        if !places.isEmpty {
            blocks.append(.placeList(id: "places.gen", title: "Plekken", places: places, showRouteButton: true, routeDifficulty: .all))
        } else if !lifts.isEmpty {
            blocks.append(.liftList(id: "lifts.gen", title: "Liften", lifts: lifts, totalMatchingCount: lifts.count))
        }

        let followUps = [
            SkiGenUISuggestion(id: "fu.unskied", title: "Nog niet geskied", systemImage: "checklist", query: "Welke pistes heb ik nog niet geskied?", directIntent: .unskiedRuns),
            SkiGenUISuggestion(id: "fu.food", title: "Lunchhut dichtbij", systemImage: "fork.knife", query: "Waar is een lunchhut in de buurt?", directIntent: .nearbyFood),
            SkiGenUISuggestion(id: "fu.weather", title: "Weer bovenop", systemImage: "cloud.snow", query: "Hoe is het weer bovenop?", directIntent: .weatherNow),
        ]

        return SkiGenUICanvas(
            query: query,
            blocks: blocks,
            followUps: followUps,
            isStreaming: false,
            engineSource: .localDeterministic
        )
    }

    // MARK: - Intentie-herkenning & teksthulpfuncties

    private static func words(in normalized: String) -> [String] {
        normalized
            .split { !($0.isLetter || $0.isNumber || $0 == "/" || $0 == "-") }
            .map(String.init)
    }

    private static func containsAnyWord(_ candidates: [String], in wordList: [String]) -> Bool {
        let set = Set(wordList)
        return candidates.contains { set.contains($0) }
    }

    private static func isHistoryQuery(_ s: String) -> Bool {
        let w = words(in: s)
        let wholeWords = [
            "skidag", "skidagen", "seizoen", "seizoenen", "topsnelheid", "vergelijk",
            "vergelijken", "gemiddeld", "gemiddelde", "slopes", "record", "records",
            "hoogtemeters", "februari", "januari", "maart", "december", "november", "april",
        ]
        let phrases = ["snelste afdaling", "mijn record", "beste dag", "langste dag", "vorige keer"]
        return containsAnyWord(wholeWords, in: w) || phrases.contains { s.contains($0) }
    }

    private static func isWeatherQuery(_ s: String) -> Bool {
        let w = words(in: s)
        let wholeWords = [
            "weer", "bergweer", "weerbericht", "sneeuw", "sneeuwt", "sneeuwval",
            "sneeuwhoogte", "wind", "winderig", "temperatuur", "graden", "koud",
            "zon", "zonnig", "zonneschijn", "mist", "mistig", "vorst", "voorspelling", "bewolkt",
        ]
        return containsAnyWord(wholeWords, in: w)
    }

    private static func isValleyRouteQuery(_ s: String) -> Bool {
        let w = words(in: s)
        let hasValley = containsAnyWord(
            ["dal", "dalstation", "dalafdaling", "dalroute", "beneden", "parkeerplaats", "dorp"],
            in: w
        )
        let hasReturn = containsAnyWord(["terug", "route", "naar", "beneden", "dalroute", "dalafdaling"], in: w)
            || s.contains("hoe kom")
            || s.contains("laatste lift")
        return hasValley && hasReturn
    }

    private static func isLiftQuery(_ s: String) -> Bool {
        let w = words(in: s)
        let wholeWords = [
            "lift", "liften", "gondel", "gondels", "stoeltjeslift", "stoeltjesliften",
            "sleeplift", "sleepliften", "verwarmde", "verwarmd", "kap", "beschut", "beschutte",
        ]
        return containsAnyWord(wholeWords, in: w)
    }

    private static func isRunQuery(_ s: String) -> Bool {
        let w = words(in: s)
        let wholeWords = [
            "piste", "pistes", "afdaling", "afdalingen", "geskied", "ongeskied",
            "blauw", "blauwe", "rood", "rode", "zwart", "zwarte", "groen", "groene",
            "beginner", "beginners", "opwarm", "opwarmpiste", "opwarmpistes",
            "makkelijk", "makkelijke", "moeilijk", "moeilijke", "langste", "kortste",
        ]
        return containsAnyWord(wholeWords, in: w) || s.contains("nog niet") || s.contains("te doen")
    }

    public static func detectPlaceCategory(from normalized: String) -> MountainPlaceCategory? {
        let w = words(in: normalized)
        if containsAnyWord(
            ["lunch", "lunchen", "lunchhut", "eten", "drinken", "hut", "hutten", "berghut", "berghutten", "restaurant", "restaurants", "cafe", "bar", "koffie", "apres", "apresski"],
            in: w
        ) {
            return .food
        }
        if containsAnyWord(["uitzicht", "uitzichtpunt", "uitzichtpunten", "panorama", "toppen", "fotopunt", "viewpoint"], in: w) {
            return .views
        }
        if containsAnyWord(["wc", "toilet", "toiletten", "ehbo", "arts", "dokter", "schuilhut"], in: w)
            || normalized.contains("eerste hulp") {
            return .practical
        }
        if containsAnyWord(["parkeren", "parking", "parkeerplaats", "skibus", "bus", "verhuur", "skiverhuur", "winkel", "geldautomaat", "pinautomaat"], in: w) {
            return .services
        }
        return nil
    }

    public static func parseDifficultyFilter(from normalized: String) -> MountainDifficultyFilter {
        if normalized.contains("zonder zwart") || normalized.contains("geen zwart") {
            return .intermediate
        }
        if normalized.contains("blauw") || normalized.contains("groen") || normalized.contains("beginner") || normalized.contains("makkelijk") || normalized.contains("opwarm") {
            return .easy
        }
        if normalized.contains("rood") || normalized.contains("rode") || normalized.contains("gemiddeld") {
            return .intermediate
        }
        if normalized.contains("zwart") || normalized.contains("moeilijk") || normalized.contains("steil") || normalized.contains("uitdag") {
            return .advanced
        }
        return .all
    }

    public static func parseRouteDifficulty(from normalized: String, convention: RunConvention) -> MaxDifficulty {
        if normalized.contains("alleen blauw") || normalized.contains("uitsluitend blauw") || normalized.contains("alleen groen") {
            return .easyStrict
        }
        if normalized.contains("blauw") || normalized.contains("groen") || normalized.contains("makkelijk") || normalized.contains("beginner") {
            return .easy
        }
        if normalized.contains("zonder zwart") || normalized.contains("geen zwart") || normalized.contains("tot rood") || normalized.contains("rood") || normalized.contains("rode") {
            return .intermediate
        }
        return .all
    }

    public static func difficultyPreferenceLabel(_ max: MaxDifficulty, convention: RunConvention) -> String {
        switch (max, convention) {
        case (.all, _): return "Snelste route"
        case (.intermediate, .northAmerica): return "Tot blauw"
        case (.intermediate, _): return "Tot rood (zonder zwart)"
        case (.easy, .europe): return "Liever blauw"
        case (.easy, _): return "Liever groen"
        case (.easyStrict, .europe): return "Alleen blauw"
        case (.easyStrict, _): return "Alleen groen"
        }
    }

    private static func findMentionedDestination(
        in normalized: String,
        context: MountainQuestionContext
    ) -> RouteEndpoint? {
        for poi in context.pois where !poi.name.isEmpty {
            let pNorm = normalize(poi.name)
            if pNorm.count >= 4 && normalized.contains(pNorm) {
                return RouteEndpoint(label: poi.name, lon: poi.lon, lat: poi.lat)
            }
        }
        for lift in context.lifts where !lift.props.name.isEmpty && lift.midpoint.count >= 2 {
            let lNorm = normalize(lift.props.name)
            if lNorm.count >= 4 && normalized.contains(lNorm) {
                return RouteEndpoint(label: lift.props.name, lon: lift.midpoint[0], lat: lift.midpoint[1])
            }
        }
        for run in context.runs where run.midpoint.count >= 2 {
            let nameNorm = normalize(run.props.name)
            if nameNorm.count >= 4 && normalized.contains(nameNorm) {
                return RouteEndpoint(label: run.props.name, lon: run.midpoint[0], lat: run.midpoint[1])
            }
            let refNorm = normalize(run.props.ref)
            if !refNorm.isEmpty && normalized.contains("piste \(refNorm)") {
                let label = run.props.name.isEmpty ? "Piste \(run.props.ref)" : "\(run.props.ref) \(run.props.name)"
                return RouteEndpoint(label: label, lon: run.midpoint[0], lat: run.midpoint[1])
            }
        }
        return nil
    }

    private static func extractSeasonFilter(from normalized: String) -> String? {
        // Zoekt patronen als "2025/2026", "2025-2026" of los jaartal "2026".
        let tokens = normalized.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "?" })
        for tok in tokens {
            let s = String(tok)
            if s.count == 9, s.contains("/") || s.contains("-") {
                let clean = s.replacingOccurrences(of: "-", with: "/")
                let parts = clean.split(separator: "/")
                if parts.count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil {
                    return clean
                }
            }
        }
        return nil
    }

    private static func findMentionedDay(in normalized: String, days: [TrackDaySummary]) -> TrackDaySummary? {
        let months: [(String, String)] = [
            ("januari", "-01-"), ("februari", "-02-"), ("maart", "-03-"), ("april", "-04-"),
            ("mei", "-05-"), ("juni", "-06-"), ("juli", "-07-"), ("augustus", "-08-"),
            ("september", "-09-"), ("oktober", "-10-"), ("november", "-11-"), ("december", "-12-"),
        ]
        for (name, code) in months where normalized.contains(name) {
            let inMonth = days.filter { $0.date.contains(code) }
            // Zoek specifiek dagnummer naast de maandnaam (bijv. "10 februari").
            for day in inMonth {
                if let dayNum = Int(day.date.suffix(2)),
                   normalized.contains("\(dayNum) \(name)") || normalized.contains("\(String(format: "%02d", dayNum)) \(name)") {
                    return day
                }
            }
            if let first = inMonth.first {
                return first
            }
        }
        return nil
    }

    public static func resolvedDayPlace(_ day: TrackDaySummary, areaNamesById: [String: String]) -> String {
        if let aid = day.areaId, let areaName = areaNamesById[aid], !areaName.isEmpty {
            return areaName
        }
        return day.locationName ?? ""
    }

    public static func formatDayMetrics(_ day: TrackDaySummary) -> String {
        var parts: [String] = []
        if day.runCount > 0 {
            parts.append("\(day.runCount) afd.")
        }
        parts.append(TrackAnalyzer.formatDistance(day.displayMeters))
        if day.vertical > 0 {
            parts.append("\(Int(day.vertical.rounded())) m ↓")
        }
        if day.topSpeed > 0 {
            parts.append("max \(TrackAnalyzer.formatKmh(day.topSpeed))")
        }
        return parts.joined(separator: " · ")
    }

    public static func formatDutchDate(_ isoDate: String) -> String {
        let parts = isoDate.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return isoDate
        }
        let monthNames = [
            "", "jan", "feb", "mrt", "apr", "mei", "jun",
            "jul", "aug", "sep", "okt", "nov", "dec",
        ]
        let mLabel = (1...12).contains(month) ? monthNames[month] : "\(month)"
        return "\(day) \(mLabel) \(year)"
    }

    public static func formatShortDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return DutchDistance.text(meters)
        }
        return "\(max(10, Int((meters / 10.0).rounded()) * 10)) m"
    }

    public static func haversineMeters(lon1: Double, lat1: Double, lon2: Double, lat2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return r * c
    }

    public static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nl_NL"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

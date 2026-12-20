import SwiftUI
import UIKit

/// Routeplanner: Van/Naar (met zoeken, eigen locatie en "Kies op de kaart"), moeilijkheidsvoorkeur en routestukken.
struct RouteView: View {
    @Bindable var model: AppModel
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var missingLocation = false
    @State private var locating = false
    @State private var pickerQuery = ""
    @State private var pickerMatchedPlaces: [Poi] = []
    @State private var shareText: String?

    private struct PrefOption: Identifiable {
        let max: MaxDifficulty
        let label: String
        let note: String
        let dotColor: Color
        var id: String { max.rawValue }
    }

    private var rc: RunConvention {
        model.activeArea?.rc ?? .europe
    }

    private var prefOptions: [PrefOption] {
        let easyLabel: String
        let interLabel: String
        let easyHex: String
        let interHex: String
        switch rc {
        case .europe:
            easyLabel = "blauw"; interLabel = "rood"; easyHex = "#1a66d1"; interHex = "#d8283a"
        case .northAmerica:
            easyLabel = "groen"; interLabel = "blauw"; easyHex = "#1f9a4b"; interHex = "#1a66d1"
        case .japan:
            easyLabel = "groen"; interLabel = "rood"; easyHex = "#1f9a4b"; interHex = "#d8283a"
        }
        return [
            PrefOption(max: .all, label: "Snelste", note: "Ook moeilijke pistes. Geen freeride.", dotColor: .primary),
            PrefOption(max: .intermediate, label: "Tot \(interLabel)", note: "Alleen \(interLabel) of makkelijker", dotColor: Color(hex: interHex)),
            PrefOption(max: .easy, label: "Liever \(easyLabel)", note: "Let op, ook moeilijkere pistes zijn mogelijk.", dotColor: Color(hex: easyHex)),
            PrefOption(max: .easyStrict, label: "Alleen \(easyLabel)", note: "Desnoods een lift omlaag", dotColor: Color(hex: easyHex)),
        ]
    }

    var body: some View {
        List {
            endpointsSection
            if let date = model.routeDraft.to?.familyMeasurement ?? model.routeDraft.from?.familyMeasurement {
                Section {
                    TimelineView(.periodic(from: .now, by: 10)) { tick in
                        let stale = tick.date.timeIntervalSince(date) >= 180
                        Label(stale ? "Oude positie van \(date.formatted(date: .omitted, time: .shortened)). Kijk bij Familie voor een nieuwere positie."
                              : "Positie om \(date.formatted(date: .omitted, time: .shortened)). De route volgt dit familielid niet live.",
                              systemImage: stale ? "clock.badge.exclamationmark" : "mappin")
                            .font(.footnote)
                            .foregroundStyle(stale ? SkikaartColor.warn : Color.secondary)
                    }
                }
            }

            if let field = model.routeDraft.picking {
                pickerSection(for: field)
            } else {
                preferencesSection
                resultSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle("Route")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: shareTriggerKey) {
            await refreshShareText()
        }
        .task(id: "\(pickerQuery)|\(model.pois.count)") {
            await refreshPickerPlaces()
        }
    }

    private func refreshPickerPlaces() async {
        let trimmed = pickerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let core = model.core, !model.pois.isEmpty else {
            pickerMatchedPlaces = []
            return
        }
        let userCoord = model.location.lastCoordinate
        let found = (try? await core.searchPois(
            model.pois,
            query: trimmed,
            limit: 15,
            fromLon: userCoord?.longitude,
            fromLat: userCoord?.latitude
        )) ?? []
        if !Task.isCancelled {
            pickerMatchedPlaces = found
        }
    }

    private var hasFamilyPosition: Bool {
        model.routeDraft.to?.familyMeasurement != nil || model.routeDraft.from?.familyMeasurement != nil
    }

    private var shareTriggerKey: String {
        if hasFamilyPosition { return "private-family-position" }
        let points = [model.routeDraft.from, model.routeDraft.to].compactMap { $0 }.map { "\($0.lon),\($0.lat)" }.joined(separator: "|")
        return points + "|\(model.routeDraft.from?.label ?? "")|\(model.routeDraft.to?.label ?? "")|\(model.routeDraft.max.rawValue)"
    }

    private var endpointsSection: some View {
        Section {
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    Circle().fill(SkikaartColor.ok).frame(width: 10, height: 10)
                    Rectangle().fill(SkikaartColor.line).frame(width: 2, height: 26)
                    Circle().fill(SkikaartColor.danger).frame(width: 10, height: 10)
                }
                .accessibilityHidden(true)

                VStack(spacing: 0) {
                    endpointButton(field: .from, value: model.routeDraft.from)
                    Divider()
                    endpointButton(field: .to, value: model.routeDraft.to)
                }

                if model.routeDraft.from != nil && model.routeDraft.to != nil {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        model.swapRouteEndpoints()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Van en naar omwisselen")
                    .accessibilityIdentifier("route.swapButton")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func endpointButton(field: RouteField, value: RouteEndpoint?) -> some View {
        let active = model.routeDraft.picking == field
        return Button {
            pickerQuery = ""
            if active {
                model.routeDraft.picking = nil
                model.routeDraft.mapPickActive = false
            } else {
                model.sheetDetent = .large
                model.routeDraft.picking = field
                model.routeDraft.mapPickActive = false
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(field == .from ? "Van" : "Naar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                Text(value?.label ?? (field == .from ? "Kies een beginpunt" : "Kies een bestemming"))
                    .font(.body.weight(.medium))
                    .foregroundStyle(value != nil ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(field == .from ? "route.fromButton" : "route.toButton")
    }

    @ViewBuilder
    private func pickerSection(for field: RouteField) -> some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(
                    field == .from ? "Zoek beginpunt: piste, lift of hut" : "Zoek bestemming: piste, lift of hut",
                    text: $pickerQuery
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityIdentifier("route.pickerField")
            }

            if pickerQuery.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        locating = true
                        missingLocation = false
                        Task {
                            defer { locating = false }
                            guard let coord = await model.location.requestCurrentLocation() else {
                                missingLocation = true
                                return
                            }
                            guard model.routeDraft.picking == field, !model.routeDraft.mapPickActive else { return }
                            model.setRouteEndpoint(RouteEndpoint(label: "Mijn locatie", lon: coord.longitude, lat: coord.latitude), for: field)
                        }
                    } label: {
                        Label(locating ? "Zoeken…" : "Mijn locatie", systemImage: "location.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .disabled(locating)

                    Button {
                        model.startRouteMapPick(for: field)
                    } label: {
                        Label("Kies op de kaart", systemImage: "mappin.and.ellipse")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                }
            }

            if missingLocation {
                Text("Geen nauwkeurige positie. Kies een punt op de kaart of zoek een piste.")
                    .font(.footnote)
            }
            if model.routeDraft.mapPickActive {
                Label("Tik op de kaart op het punt dat je wilt.", systemImage: "hand.tap")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }
        }

        let q = pickerQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredPlaces: [Poi] = q.isEmpty
            ? Array(model.browsablePlaces.filter { $0.onSlope == true && ["restaurant", "hut", "cafe", "bar"].contains($0.kind) }.prefix(6))
            : pickerMatchedPlaces
        let matches = q.isEmpty ? model.runs : model.runs.filter {
            $0.props.name.lowercased().contains(q) || $0.props.ref.lowercased().contains(q) || $0.props.label.lowercased().contains(q)
        }
        let exact = matches.filter { !q.isEmpty && $0.props.ref.lowercased() == q }
        let filteredRuns = Array(matches.lazy.filter { q.isEmpty || $0.props.ref.lowercased() != q }.prefix(20))
        let filteredLifts = Array((q.isEmpty ? model.lifts : model.lifts.filter {
            $0.props.name.lowercased().contains(q) || $0.props.label.lowercased().contains(q)
        }).prefix(20))

        if !exact.isEmpty {
            runChoices(exact, title: "Piste " + q.uppercased(), field: field)
        }

        if !filteredPlaces.isEmpty {
            Section(q.isEmpty ? "Hutten en restaurants op de berg" : "Plekken") {
                ForEach(filteredPlaces) { poi in
                    Button {
                        model.setRouteEndpoint(RouteEndpoint(label: poi.name, lon: poi.lon, lat: poi.lat), for: field)
                    } label: {
                        PoiListRow(poi: poi)
                    }
                    .tint(.primary)
                }
            }
        }

        if !filteredRuns.isEmpty {
            runChoices(filteredRuns, title: exact.isEmpty ? "Pistes" : "Andere pistes", field: field)
        }

        if !filteredLifts.isEmpty {
            Section("Liften") {
                ForEach(filteredLifts) { lift in
                    Button {
                        pickLiftEndpoint(lift, for: field)
                    } label: {
                        LiftListRow(lift: lift)
                    }
                    .tint(.primary)
                }
            }
        }
    }

    private var preferencesSection: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                ForEach(prefOptions) { opt in
                    prefButton(opt)
                }
            }
            .listRowBackground(Color.clear)

            if let note = prefOptions.first(where: { $0.max == model.routeDraft.max })?.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
    }

    private func prefButton(_ opt: PrefOption) -> some View {
        let active = model.routeDraft.max == opt.max
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            model.setRouteMax(opt.max)
        } label: {
            HStack(spacing: 6) {
                if active {
                    Image(systemName: "checkmark")
                } else {
                    Circle().fill(opt.dotColor).frame(width: 9, height: 9)
                }
                Text(opt.label).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glass)
        .tint(active ? Color.accentColor : Color.primary)
        .accessibilityLabel(opt.label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder
    private var resultSection: some View {
        if model.routeDraft.isCalculating {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Route berekenen…")
                        .foregroundStyle(.secondary)
                }
            }
        } else if let err = model.routeDraft.errorMessage {
            Section {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(SkikaartColor.warn)
            }
        } else if let outcome = model.routeDraft.outcome, outcome.ok, let result = outcome.result, let legs = outcome.legs {
            let totalMinutes = max(1, Int((result.seconds / 60.0).rounded()))
            let liftCount = legs.filter { $0.kind == "lift" }.count
            let skiMeters = legs.filter { $0.kind == "ski" }.reduce(0.0) { $0 + $1.meters }

            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(totalMinutes) min")
                            .accessibilityIdentifier("route.totalMinutes")
                            .font(.title2.bold())
                            .monospacedDigit()
                        Text("\(liftCount) \(liftCount == 1 ? "lift" : "liften") · \(formatDist(skiMeters)) skiën")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    if !hasFamilyPosition, let shareText {
                        ShareLink(item: shareText) {
                            Label("Deel", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 2)
                if !hasFamilyPosition, let meet = model.family.state?.meet, let to = model.routeDraft.to,
                   to.lon == meet.lon, to.lat == meet.lat {
                    TimelineView(.everyMinute) { tick in
                        if let eta = meet.arrival(at: tick.date, minutes: totalMinutes) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Aankomst rond \(eta.time, style: .time)", systemImage: "clock")
                                    .font(.headline).monospacedDigit()
                                Text(eta.margin == 0 ? "Rond de afgesproken tijd" :
                                        "\(abs(eta.margin)) min \(eta.margin > 0 ? "vóór" : "na") de afspraak van \(meet.time)")
                                    .foregroundStyle(eta.margin < 0 ? SkikaartColor.warn : Color.primary)
                                Text("Bij vertrek nu vanaf het gekozen startpunt. Wachttijden kunnen afwijken.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("family.meetingETA")
                }
            }

            Section("Routestukken") {
                ForEach(Array(legs.enumerated()), id: \.offset) { idx, leg in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        model.selectRouteLeg(idx)
                    } label: {
                        RouteLegRow(
                            leg: leg,
                            index: idx,
                            convention: rc,
                            isActive: model.routeDraft.activeLegIndex == idx
                        )
                    }
                    .tint(.primary)
                }
            }

            Section {
                Text("Geschatte reistijd. Geen actuele sluitingen of laatste lifttijden. Controleer de borden op de piste.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else if model.routeDraft.from == nil || model.routeDraft.to == nil {
            Section {
                Text("Kies een begin- en eindpunt door op een veld hierboven te tikken.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func runChoices(_ runs: [RunSummary], title: String, field: RouteField) -> some View {
        Section(title) {
            ForEach(runs) { run in
                Button {
                    pickRunEndpoint(run, for: field)
                } label: {
                    RunListRow(run: run)
                }
                .tint(.primary)
                .accessibilityIdentifier("route.pickRun.\(run.props.ref.isEmpty ? run.key : run.props.ref)")
            }
        }
    }

    private func pickRunEndpoint(_ run: RunSummary, for field: RouteField) {
        let fallbackName = run.props.name.isEmpty ? (run.props.ref.isEmpty ? run.kindLabel : "Piste \(run.props.ref)") : run.props.name
        Task {
            if let core = model.core, let area = model.activeArea {
                _ = await model.dem.preloadTiles(for: area.b, maxConcurrent: 4)
                let elev = model.dem.syncElevationProvider()
                if let ep = try? await core.runStartEndpoint(runKey: run.key, elevation: elev) {
                    model.setRouteEndpoint(ep, for: field)
                    return
                }
            }
            if run.midpoint.count >= 2 {
                model.setRouteEndpoint(RouteEndpoint(label: fallbackName, lon: run.midpoint[0], lat: run.midpoint[1]), for: field)
            }
        }
    }

    private func pickLiftEndpoint(_ lift: LiftSummary, for field: RouteField) {
        let fallbackName = lift.props.label.isEmpty ? lift.typeLabel : lift.props.label
        Task {
            if let core = model.core, let area = model.activeArea {
                _ = await model.dem.preloadTiles(for: area.b, maxConcurrent: 4)
                let elev = model.dem.syncElevationProvider()
                if let ep = try? await core.liftBottomEndpoint(liftId: lift.id, elevation: elev) {
                    model.setRouteEndpoint(ep, for: field)
                    return
                }
            }
            if lift.midpoint.count >= 2 {
                model.setRouteEndpoint(RouteEndpoint(label: fallbackName, lon: lift.midpoint[0], lat: lift.midpoint[1]), for: field)
            }
        }
    }

    private func refreshShareText() async {
        guard !hasFamilyPosition, let from = model.routeDraft.from, let to = model.routeDraft.to, let core = model.core else {
            shareText = nil
            return
        }
        let payload = SharedPayload(
            kind: "route",
            area: model.activeArea?.id,
            from: SharedCoord(lon: from.lon, lat: from.lat, name: from.label),
            to: SharedCoord(lon: to.lon, lat: to.lat, name: to.label),
            max: model.routeDraft.max
        )
        if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
            shareText = "Route van \(from.label) naar \(to.label): \(url)"
        }
    }

    private func formatDist(_ m: Double) -> String {
        if m >= 1000 { return String(format: "%.1f km", m / 1000.0) }
        return "\(Int(m.rounded())) m"
    }
}

private struct RouteLegRow: View {
    let leg: RouteLeg
    let index: Int
    let convention: RunConvention
    let isActive: Bool

    private var minutesText: String {
        leg.seconds < 90 ? "1 min" : "\(Int((leg.seconds / 60.0).rounded())) min"
    }

    private var distText: String {
        if leg.meters >= 1000 { return String(format: "%.1f km", leg.meters / 1000.0) }
        return "\(Int(leg.meters.rounded())) m"
    }

    private var titleAndSub: (title: String, sub: String) {
        if leg.kind == "lift", let lift = leg.lift {
            let prefix = leg.down == true ? "Neem omlaag:" : "Neem"
            let name = lift.label.isEmpty ? lift.liftType : lift.label
            return ("\(prefix) \(name)", "ongeveer \(minutesText) met wachten")
        }
        if leg.kind == "walk" {
            return ("Loop \(distText)", "ongeveer \(minutesText)")
        }
        var names: [String] = []
        for r in leg.runs ?? [] {
            let label = !r.name.isEmpty ? r.name : (!r.ref.isEmpty ? "piste \(r.ref)" : "piste")
            if !names.contains(label) { names.append(label) }
        }
        let via = names.isEmpty ? "via pistes" : "via \(names.prefix(4).joined(separator: ", "))"
        return ("Ski \(distText)", "\(via) · \(minutesText)")
    }

    private var badgeColorHex: String {
        switch leg.hardest {
        case "novice": return "#1f9a4b"
        case "easy": return convention == .europe ? "#1a66d1" : "#1f9a4b"
        case "intermediate": return convention == .northAmerica ? "#1a66d1" : "#d8283a"
        case "advanced", "expert": return "#1f242c"
        case "freeride", "extreme": return "#e07b18"
        default: return "#5b6b7c"
        }
    }

    var body: some View {
        let text = titleAndSub
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 18)

            if leg.kind == "lift" {
                Image(systemName: LiftSymbol.systemName(for: leg.lift?.liftType ?? "chair_lift"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
            } else if leg.kind == "walk" {
                Image(systemName: "figure.walk")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            } else {
                PisteBadge(
                    label: "",
                    colorHex: badgeColorHex,
                    shape: "circle",
                    accessibilityText: leg.hardest ?? "piste"
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(text.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(text.sub)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Text(isActive ? "In beeld" : "Toon")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
        .padding(.vertical, 3)
    }
}

import SwiftUI
import UIKit

/// Overzicht van het geopende skigebied: samenvatting, acties, kleurfilter en pistes/liften/plekken.
struct AreaView: View {
    @Bindable var model: AppModel
    let area: SkiArea
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sendingPosition = false
    @State private var shareFeedback: String?

    var body: some View {
        List {
            if let banner = model.statusBanner {
                Section {
                    Label(banner, systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(SkikaartColor.warn)
                }
            }

            if let err = model.errorMessage {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(SkikaartColor.danger)
                    Button("Probeer opnieuw") { model.openArea(area) }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    areaStats
                    actionRow
                    ReturnPointControl(model: model, areaID: area.id).id(area.id)

                    if let whereRes = model.whereAmIResult {
                        HStack(spacing: 10) {
                            Text(whereRes.text)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ShareLink(item: "\(whereRes.text) \(whereRes.shareURL)") {
                                Label("Deel", systemImage: "square.and.arrow.up")
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.glass)
                            .tint(.primary)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(.secondary.opacity(0.10), in: .rect(cornerRadius: 12))
                        if model.family.creds != nil {
                            Button {
                                sendingPosition = true
                                shareFeedback = nil
                                Task {
                                    let sent = await model.family.shareOnce(whereRes, areaId: area.id)
                                    sendingPosition = false
                                    if model.whereAmIResult == whereRes {
                                        shareFeedback = sent ? "Gedeeld met je familie." : "Niet verzonden. Controleer je verbinding."
                                    }
                                }
                            } label: {
                                Label(sendingPosition ? "Versturen…" : "Deel één keer met familie", systemImage: "person.2")
                                    .frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.glass)
                            .disabled(sendingPosition)
                            .accessibilityIdentifier("area.shareOnce")
                            if let shareFeedback { Text(shareFeedback).font(.footnote) }
                        }
                    }
                }
                .padding(.vertical, 2)
                .alert(
                    "Geen locatie",
                    isPresented: Binding(
                        get: { model.whereAmIError != nil },
                        set: { if !$0 { model.whereAmIError = nil } }
                    )
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.whereAmIError ?? "")
                }

                if let weather = model.activeWeather {
                    WeatherSummaryRow(weather: weather) {
                        model.openWeather()
                    }
                } else if model.isLoadingWeather {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Bergweer laden…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !model.runs.isEmpty && model.skiedCountInActiveArea > 0 {
                    skiedProgressRow
                }
            }

            Section {
                tabPicker
                    .accessibilityIdentifier("area.tabPicker")
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)

                if model.areaTab == .runs && (!model.activeComposition.isEmpty || model.skiedCountInActiveArea > 0) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(model.activeComposition, id: \.key) { seg in
                                let isSelected = model.colorFilterHex == seg.color
                                colorChip(segment: seg, isSelected: isSelected)
                            }
                            skiedFilterChip(.skied, systemImage: "checkmark.circle.fill")
                            skiedFilterChip(.todo, systemImage: "circle")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if model.areaTab == .places && !model.pois.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(PlaceFilter.allCases) { filter in
                                let isSelected = model.placeFilter == filter
                                placeChip(filter: filter, isSelected: isSelected)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }

            contentSection

            if !model.nearbyAreas.isEmpty {
                Section("Skigebieden in de buurt") {
                    ForEach(model.nearbyAreas) { other in
                        Button {
                            model.openArea(other)
                        } label: {
                            AreaSummaryRow(area: other)
                        }
                        .tint(.primary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 2, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
    }

    private var areaStats: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Label(String("\(Int(area.km.rounded())) km"), systemImage: "figure.skiing.downhill")
                .accessibilityLabel("\(Int(area.km.rounded())) kilometer piste")
            Label(String("\(area.lifts) liften"), systemImage: "cablecar.fill")
            if let bot = area.bot, let top = area.top {
                Label(String("\(Int(bot.rounded()))–\(Int(top.rounded())) m"), systemImage: "mountain.2.fill")
                    .accessibilityLabel("Van \(Int(bot.rounded())) tot \(Int(top.rounded())) meter hoogte")
            }
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .labelStyle(CompactLabelStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Drie gelijke actieknoppen naast elkaar (Apple Kaarten-stijl): route, offline bewaren, waar ben ik.
    private var actionRow: some View {
        let offRec = model.offline.record(for: area.id)
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button {
                model.openRoute()
            } label: {
                ActionTileLabel(title: "Route", systemImage: "arrow.turn.up.right")
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .accessibilityIdentifier("area.routeButton")

            Button {
                model.openOffline()
            } label: {
                Group {
                    if offRec?.isFull == true {
                        ActionTileLabel(title: "Offline", systemImage: "checkmark.circle.fill", iconColor: SkikaartColor.ok)
                    } else if offRec?.isPartial == true {
                        ActionTileLabel(title: "Deels offline", systemImage: "exclamationmark.triangle.fill", iconColor: SkikaartColor.warn)
                    } else {
                        ActionTileLabel(title: "Download", systemImage: "arrow.down.circle")
                    }
                }
                .foregroundStyle(.primary)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .accessibilityIdentifier("area.offlineButton")

            Button {
                shareFeedback = nil
                Task { await model.runWhereAmI() }
            } label: {
                ActionTileLabel(
                    title: model.isLocatingWhereAmI ? "Zoeken…" : "Waar ben ik?",
                    systemImage: "location.magnifyingglass",
                    isBusy: model.isLocatingWhereAmI
                )
                .foregroundStyle(.primary)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .disabled(model.isLocatingWhereAmI)
            .accessibilityIdentifier("area.whereAmIButton")
        }
    }

    private var tabs: some View {
        Picker("Onderdeel", selection: $model.areaTab) {
            ForEach(AreaTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
    }

    @ViewBuilder
    private var tabPicker: some View {
        if typeSize.isAccessibilitySize {
            tabs.pickerStyle(.menu)
        } else {
            tabs.pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func colorChip(segment: CompositionSegment, isSelected: Bool) -> some View {
        let label = "\(segment.label) \(Int(segment.km.rounded())) km"
        let isBlackInDark = colorScheme == .dark && segment.color.lowercased() == "#15191e"
        if isSelected {
            Button {
                model.toggleColorFilter(segment.color)
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: segment.color))
                        .overlay { Circle().stroke(.white, lineWidth: 1) }
                        .frame(width: 11, height: 11)
                    Image(systemName: "checkmark")
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                }
            }
            .buttonStyle(.glassProminent)
            .tint(Color(hex: "#124997"))
            .controlSize(.large)
            .accessibilityLabel("Filter \(segment.label), actief")
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                model.toggleColorFilter(segment.color)
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: segment.color))
                        .overlay {
                            Circle()
                                .stroke(isBlackInDark ? Color.white.opacity(0.45) : .clear, lineWidth: 1)
                        }
                        .frame(width: 11, height: 11)
                    Text(label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                }
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .controlSize(.large)
            .accessibilityLabel("Filter op \(segment.label)")
        }
    }

    @ViewBuilder
    private func placeChip(filter: PlaceFilter, isSelected: Bool) -> some View {
        if isSelected {
            Button {
                model.togglePlaceFilter(filter)
            } label: {
                Label(filter.rawValue, systemImage: filter.systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityLabel("Filter \(filter.rawValue), actief")
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                model.togglePlaceFilter(filter)
            } label: {
                Label(filter.rawValue, systemImage: filter.systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .controlSize(.large)
            .accessibilityLabel("Filter op \(filter.rawValue)")
        }
    }

    private var skiedProgressRow: some View {
        let skied = model.skiedCountInActiveArea
        let total = max(1, model.runs.count)
        let pct = Int((Double(skied) / Double(total) * 100.0).rounded())
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("\(skied) van \(total) pistes geskied", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SkikaartColor.ok)
                Spacer()
                Text("\(pct)%")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(skied), total: Double(total))
                .tint(SkikaartColor.ok)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("area.skiedProgress")
    }

    @ViewBuilder
    private func skiedFilterChip(_ filter: SkiedRunFilter, systemImage: String) -> some View {
        let isSelected = model.skiedRunFilter == filter
        if isSelected {
            Button {
                model.toggleSkiedRunFilter(filter)
            } label: {
                Label(filter.rawValue, systemImage: systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.glassProminent)
            .tint(filter == .skied ? SkikaartColor.ok : Color.accentColor)
            .controlSize(.large)
            .accessibilityLabel("Filter \(filter.rawValue), actief")
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                model.toggleSkiedRunFilter(filter)
            } label: {
                Label(filter.rawValue, systemImage: systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .controlSize(.large)
            .accessibilityLabel("Filter op \(filter.rawValue)")
        }
    }

    @ViewBuilder
    private var emptyRuns: some View {
        if let hex = model.colorFilterHex, model.skiedRunFilter == .all,
           let area = model.activeArea {
            VStack(alignment: .leading, spacing: 12) {
                Text("Er zijn geen pistes met een naam of nummer in deze lijst. De kilometers tellen ook stukken zonder naam mee.")
                    .foregroundStyle(.secondary)
                Button {
                    Task {
                        let bounds = try? await model.core?.colorBounds(areaId: area.id, color: hex)
                        guard model.activeArea?.id == area.id, model.colorFilterHex == hex else { return }
                        model.isMapSheetPresented = false
                        model.fitBounds(bounds ?? area.b, animated: !UIAccessibility.isReduceMotionEnabled)
                    }
                } label: {
                    Label("Bekijk op de kaart", systemImage: "map").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("area.viewColorOnMap")
            }
            .padding(.vertical, 4)
        } else {
            Text(model.skiedRunFilter == .all ? "Geen benoemde pistes in dit gebied." : "Geen pistes gevonden voor dit filter.")
                .foregroundStyle(.secondary)
        }
        if model.colorFilterHex != nil || model.skiedRunFilter != .all {
            Button("Wis filters") {
                model.colorFilterHex = nil
                model.skiedRunFilter = .all
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("area.clearFilters")
        }
    }

    @ViewBuilder
    private var contentSection: some View {
        if model.isLoadingArea {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Pistes en liften laden…")
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            switch model.areaTab {
            case .runs:
                let list = model.filteredRuns
                let filtered = (model.colorFilterHex != nil || model.skiedRunFilter != .all)
                let headerTitle = filtered
                    ? (model.skiedRunFilter != .all ? "\(model.skiedRunFilter.rawValue) (\(list.count))" : "Gefilterde pistes (\(list.count))")
                    : "Pistes"
                Section(list.isEmpty && model.colorFilterHex != nil && model.skiedRunFilter == .all
                        ? "Alleen op de kaart" : headerTitle) {
                    if list.isEmpty {
                        emptyRuns
                    } else {
                        ForEach(list) { run in
                            let rec = model.skiedRunRecord(run.key)
                            Button {
                                model.selectRun(run)
                            } label: {
                                RunListRow(run: run, skiedRecord: rec)
                            }
                            .tint(.primary)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    model.toggleRunSkied(run.key)
                                } label: {
                                    Label(
                                        rec != nil ? "Wis vinkje" : "Geskied",
                                        systemImage: rec != nil ? "xmark.circle" : "checkmark.circle.fill"
                                    )
                                }
                                .tint(rec != nil ? .orange : SkikaartColor.ok)
                            }
                        }
                    }
                }
            case .lifts:
                Section("Liften") {
                    if model.lifts.isEmpty {
                        Text("Geen liften in dit gebied.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.lifts) { lift in
                            Button {
                                model.selectLift(lift)
                            } label: {
                                LiftListRow(lift: lift)
                            }
                            .tint(.primary)
                            .accessibilityIdentifier("area.lift.\(lift.id)")
                        }
                    }
                }
            case .places:
                let list = model.filteredPlaces
                let title = model.placeFilter.map { "\($0.rawValue) (\(list.count))" } ?? "Plekken in het gebied"
                Section(title) {
                    if model.isLoadingPlaces && model.pois.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Hutten, restaurants en plekken laden…")
                                .foregroundStyle(.secondary)
                        }
                    } else if list.isEmpty {
                        Text(model.placeFilter != nil ? "Geen plekken gevonden voor dit filter." : "Geen plekken geladen voor dit gebied.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(list) { poi in
                            Button {
                                model.selectPoi(poi)
                            } label: {
                                PoiListRow(poi: poi)
                            }
                            .tint(.primary)
                            .accessibilityIdentifier("area.place.\(poi.id)")
                        }
                    }
                }
            }
        }
    }
}

private struct CompositionBar: View {
    let segments: [CompositionSegment]
    @Environment(\.colorScheme) private var colorScheme

    private var total: Double {
        max(0.01, segments.reduce(0) { $0 + $1.km })
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(segments, id: \.key) { seg in
                    let frac = seg.km / total
                    let isBlackInDark = colorScheme == .dark && seg.color.lowercased() == "#15191e"
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isBlackInDark ? Color(hex: "#303a4a") : Color(hex: seg.color))
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(isBlackInDark ? Color.white.opacity(0.32) : .clear, lineWidth: 0.75)
                        }
                        .frame(width: max(4, (proxy.size.width - CGFloat(max(0, segments.count - 1)) * 2) * frac))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct RunListRow: View {
    let run: RunSummary
    var skiedRecord: SkiedRunRecord? = nil

    private var lengthText: String {
        if run.length >= 1000 {
            return String(format: "%.1f km", run.length / 1000.0)
        }
        return "\(Int(run.length.rounded())) m"
    }

    var body: some View {
        HStack(spacing: 12) {
            PisteBadge(
                label: run.props.ref.isEmpty ? run.props.label : run.props.ref,
                colorHex: run.colorHex,
                shape: run.shape,
                accessibilityText: run.difficultyLabel
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(run.props.name.isEmpty ? (run.props.ref.isEmpty ? run.kindLabel : "Piste \(run.props.ref)") : run.props.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let rec = skiedRecord {
                        HStack(spacing: 2) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(SkikaartColor.ok)
                            if rec.count > 1 {
                                Text("×\(rec.count)")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(SkikaartColor.ok)
                            }
                        }
                        .accessibilityLabel(rec.count > 1 ? "Geskied, \(rec.count) keer" : "Geskied")
                    }
                }
                Text([run.difficultyLabel, run.kindLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(lengthText)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

struct LiftListRow: View {
    let lift: LiftSummary

    private var subtitle: String {
        var parts = [lift.typeLabel]
        if let occ = lift.props.occupancy, occ > 0 {
            parts.append("\(occ)-persoons")
        }
        if let mins = lift.props.durationMinutes {
            parts.append("\(mins) min")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: LiftSymbol.systemName(for: lift.props.liftType))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(lift.props.name.isEmpty ? lift.typeLabel : lift.props.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

struct PoiListRow: View {
    let poi: Poi
    @Environment(\.colorScheme) private var colorScheme

    private var subtitle: String {
        var parts: [String] = []
        if let near = poi.near, !near.isEmpty {
            parts.append(near)
        }
        if let ele = poi.ele {
            parts.append("\(ele) m")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: PoiSymbol.systemName(for: poi.kind))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(PoiSymbol.color(for: poi.kind, dark: colorScheme == .dark))
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(poi.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

/// Gebiedskop bovenin de sheet: naam, ligging en hoogte, met favoriet, zoeken en sluiten als glazen knoppen.
struct AreaHeader: View {
    @Bindable var model: AppModel
    let area: SkiArea
    @Environment(\.dynamicTypeSize) private var typeSize

    private var subtitle: String {
        var parts: [String] = []
        if !model.activeAreaPlaceText.isEmpty {
            parts.append(model.activeAreaPlaceText)
        } else {
            parts.append(contentsOf: [area.c, area.r].filter { !$0.isEmpty })
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let isFavorite = model.isFavorite(area.id)
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(area.n)
                    .font(.title3.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy) {
                            model.toggleFavorite(area.id)
                        }
                    } label: {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(isFavorite ? Color.orange : Color.primary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 46, height: 46)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(isFavorite ? "Verwijder uit favorieten" : "Zet bij favorieten")
                    .accessibilityIdentifier("area.favoriteButton")

                    Button {
                        model.openSearch()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 46, height: 46)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Zoek in \(area.n)")
                    .accessibilityIdentifier("area.searchButton")

                    Button {
                        model.closeArea()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 46, height: 46)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Sluit skigebied")
                    .accessibilityIdentifier("area.closeButton")
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

/// Icoon boven een kort label, voor gelijke actieknoppen naast elkaar.
struct ActionTileLabel: View {
    let title: String
    let systemImage: String
    var iconColor: Color?
    var isBusy = false

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else if let iconColor {
                    Image(systemName: systemImage)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(iconColor)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .frame(height: 22)
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.92)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }
}

/// Label met klein icoon dicht op de tekst.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
                .foregroundStyle(.secondary)
                .imageScale(.small)
            configuration.title
        }
    }
}

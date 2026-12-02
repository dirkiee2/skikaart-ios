import SwiftUI

/// Overzicht van het geopende skigebied: samenvatting, acties, kleurfilter en pistes/liften/plekken.
struct AreaView: View {
    @Bindable var model: AppModel
    let area: SkiArea

    private var altitudeText: String? {
        guard let bot = area.bot, let top = area.top else { return nil }
        return "\(Int(bot.rounded()))–\(Int(top.rounded())) m"
    }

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
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    if !model.activeAreaPlaceText.isEmpty || altitudeText != nil {
                        HStack(spacing: 6) {
                            if !model.activeAreaPlaceText.isEmpty {
                                Text(model.activeAreaPlaceText)
                                    .lineLimit(1)
                            }
                            if !model.activeAreaPlaceText.isEmpty && altitudeText != nil {
                                Text("·")
                            }
                            if let alt = altitudeText {
                                Text(alt)
                                    .monospacedDigit()
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 14) {
                        Label("\(Int(area.km.rounded())) km piste", systemImage: "figure.skiing.downhill")
                        Label("\(area.lifts) liften", systemImage: "cablecar.fill")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                    if !model.activeComposition.isEmpty {
                        CompositionBar(segments: model.activeComposition)
                    }

                    HStack(spacing: 10) {
                        Button {
                            model.openRoute()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.turn.up.right")
                                Text("Route")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)

                        let offRec = model.offline.record(for: area.id)
                        Button {
                            model.openOffline()
                        } label: {
                            if offRec?.isFull == true {
                                Label("Offline", systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            } else if offRec?.isPartial == true {
                                Label("Deels offline", systemImage: "exclamationmark.triangle.fill")
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label("Bewaar", systemImage: "arrow.down.circle")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(offRec?.isFull == true ? SkikaartColor.ok : (offRec?.isPartial == true ? SkikaartColor.warn : nil))
                        .controlSize(.regular)
                    }

                    Button {
                        Task { await model.runWhereAmI() }
                    } label: {
                        HStack(spacing: 6) {
                            if model.isLocatingWhereAmI {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "location.magnifyingglass")
                            }
                            Text(model.isLocatingWhereAmI ? "Locatie bepalen…" : "Waar ben ik?")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(model.isLocatingWhereAmI)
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

                    if let whereRes = model.whereAmIResult {
                        HStack(spacing: 10) {
                            Text(whereRes.text)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ShareLink(item: "\(whereRes.text) \(whereRes.shareURL)") {
                                Label("Deel", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(.secondary.opacity(0.10), in: .rect(cornerRadius: 12))
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Picker("Onderdeel", selection: $model.areaTab) {
                    ForEach(AreaTab.allCases) { tab in
                        Text(tabTitle(tab)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)

                if model.areaTab == .runs && !model.activeComposition.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(model.activeComposition, id: \.key) { seg in
                                let isSelected = model.colorFilterHex == seg.color
                                colorChip(segment: seg, isSelected: isSelected)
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
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
    }

    private func tabTitle(_ tab: AreaTab) -> String {
        switch tab {
        case .runs: return model.runs.isEmpty ? "Pistes" : "Pistes (\(model.runs.count))"
        case .lifts: return model.lifts.isEmpty ? "Liften" : "Liften (\(model.lifts.count))"
        case .places: return model.pois.isEmpty ? "Plekken" : "Plekken (\(model.pois.count))"
        }
    }

    @ViewBuilder
    private func colorChip(segment: CompositionSegment, isSelected: Bool) -> some View {
        let label = "\(segment.label) \(Int(segment.km.rounded())) km"
        if isSelected {
            Button {
                model.toggleColorFilter(segment.color)
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(.white)
                        .frame(width: 8, height: 8)
                    Text(label)
                        .font(.caption.weight(.semibold))
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: segment.color))
            .controlSize(.small)
            .accessibilityLabel("Filter \(segment.label), actief")
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                model.toggleColorFilter(segment.color)
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: segment.color))
                        .frame(width: 8, height: 8)
                    Text(label)
                        .font(.caption.weight(.medium))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("Filter op \(segment.label)")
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
                Section(model.colorFilterHex != nil ? "Gefilterde pistes (\(list.count))" : "Pistes") {
                    if list.isEmpty {
                        Text("Geen pistes gevonden voor dit filter.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(list) { run in
                            Button {
                                model.selectRun(run)
                            } label: {
                                RunListRow(run: run)
                            }
                            .tint(.primary)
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
                        }
                    }
                }
            case .places:
                Section("Plekken op de berg") {
                    if model.pois.isEmpty {
                        Text("Nog geen hutten of restaurants geladen.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.pois) { poi in
                            Button {
                                model.selectPoi(poi)
                            } label: {
                                PoiListRow(poi: poi)
                            }
                            .tint(.primary)
                        }
                    }
                }
            }
        }
    }
}

private struct CompositionBar: View {
    let segments: [CompositionSegment]

    private var total: Double {
        max(0.01, segments.reduce(0) { $0 + $1.km })
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(segments, id: \.key) { seg in
                    let frac = seg.km / total
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(hex: seg.color))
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
                Text(run.props.name.isEmpty ? (run.props.ref.isEmpty ? run.kindLabel : "Piste \(run.props.ref)") : run.props.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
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
        if let dur = lift.props.duration, dur > 0 {
            let mins = Int((dur / 60.0).rounded())
            if mins > 0 { parts.append("\(mins) min") }
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: LiftSymbol.systemName(for: lift.props.liftType))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PoiSymbol.color(for: poi.kind))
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

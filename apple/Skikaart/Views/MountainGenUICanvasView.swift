import SwiftUI
import UIKit

/// Horizontale strook met contextuele snelle vraag-chips bovenaan het Zoeken-tabblad (handschoenvriendelijk).
struct MountainQuickChipsRow: View {
    let chips: [MountainQuickChip]
    let onSelect: (MountainQuickChip) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips) { chip in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onSelect(chip)
                    } label: {
                        Label(chip.title, systemImage: chip.systemImage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .controlSize(.small)
                    .accessibilityIdentifier("genui.\(chip.id)")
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

/// Native SwiftUI-renderer voor de declaratieve `SkiGenUIBlock`-catalogus.
/// Gebruikt uitsluitend echte Skikaart-componenten zonder AI-labels of badges,
/// en is direct herbruikbaar binnen zowel het Zoeken-tabblad als toekomstige contextkaarten.
struct MountainGenUICanvasView: View {
    let model: AppModel
    let canvas: SkiGenUICanvas
    let onClear: () -> Void
    let onAction: (SkiGenUIAction) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ForEach(Array(canvas.blocks.enumerated()), id: \.element.id) { index, block in
            blockSection(block, isFirst: index == 0)
        }

        if !canvas.followUps.isEmpty && !canvas.isStreaming {
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(canvas.followUps) { suggestion in
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                onAction(.askFollowUp(query: suggestion.query, directIntent: suggestion.directIntent))
                            } label: {
                                Label(suggestion.title, systemImage: suggestion.systemImage)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.glass)
                            .tint(.primary)
                            .controlSize(.small)
                            .accessibilityIdentifier("genui.followup.\(suggestion.id)")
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
    }

    // MARK: - Blok-secties

    @ViewBuilder
    private func blockSection(_ block: SkiGenUIBlock, isFirst: Bool) -> some View {
        switch block {
        case let .summary(_, headline, detail, originNotice):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(headline)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let detail, !detail.isEmpty {
                                Text(detail)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if canvas.isStreaming {
                            ProgressView()
                                .controlSize(.small)
                                .padding(.top, 2)
                                .accessibilityLabel("Bezig met samenstellen")
                        }
                    }

                    if let originNotice {
                        originNoticeRow(originNotice)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityIdentifier("genui.summaryCard")
            } header: {
                if isFirst {
                    HStack {
                        Text(canvas.query)
                            .lineLimit(1)
                            .textCase(nil)
                        Spacer(minLength: 8)
                        Button("Wis") {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onClear()
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                        .accessibilityIdentifier("genui.clearButton")
                    }
                }
            }

        case let .routeAction(_, title, from, to, maxDifficulty, outcome, originNotice):
            Section(title) {
                routeActionContent(
                    from: from,
                    to: to,
                    maxDifficulty: maxDifficulty,
                    outcome: outcome,
                    originNotice: originNotice
                )
            }

        case let .runList(_, title, runs, skiedKeys, totalMatchingCount):
            Section {
                ForEach(runs) { run in
                    Button {
                        onAction(.openRun(run))
                    } label: {
                        RunListRow(
                            run: run,
                            skiedRecord: skiedKeys.contains(run.key)
                                ? (model.skiedRunRecord(run.key) ?? SkiedRunRecord(count: 1, lastDate: ""))
                                : nil
                        )
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("genui.run.\(run.props.ref.isEmpty ? run.key : run.props.ref)")
                }
            } header: {
                sectionCountHeader(title: title, shown: runs.count, total: totalMatchingCount)
            }

        case let .liftList(_, title, lifts, totalMatchingCount):
            Section {
                ForEach(lifts) { lift in
                    Button {
                        onAction(.openLift(lift))
                    } label: {
                        LiftListRow(lift: lift)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("genui.lift.\(lift.id)")
                }
            } header: {
                sectionCountHeader(title: title, shown: lifts.count, total: totalMatchingCount)
            }

        case let .placeList(_, title, places, showRouteButton, routeDifficulty):
            Section(title) {
                ForEach(places) { item in
                    placeActionRow(
                        item: item,
                        showRouteButton: showRouteButton,
                        routeDifficulty: routeDifficulty
                    )
                }
            }

        case let .weather(_, areaName, snapshot, focusNote):
            Section("Bergweer · \(areaName)") {
                WeatherSummaryRow(weather: snapshot) {
                    onAction(.openWeather)
                }
                if let focusNote, !focusNote.isEmpty {
                    Text(focusNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

        case let .skiDayHighlights(_, title, items):
            Section(title) {
                ForEach(items) { item in
                    Button {
                        onAction(.openSkiDay(date: item.date))
                    } label: {
                        skiDayRow(item)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("genui.skiday.\(item.date)")
                }
            }

        case let .seasonSummary(_, title, seasons, avgMeters, avgVertical, avgRuns):
            Section(title) {
                if let avgMeters, let avgVertical, let avgRuns {
                    HStack(spacing: 12) {
                        Label(TrackAnalyzer.formatDistance(avgMeters), systemImage: "figure.skiing.downhill")
                        Label("\(Int(avgVertical.rounded())) m ↓", systemImage: "arrow.down.right")
                        if avgRuns > 0 {
                            Label(String(format: "%.0f afd.", avgRuns), systemImage: "flag.checkered")
                        }
                    }
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Gemiddelde skidag")
                }

                ForEach(seasons) { season in
                    Button {
                        onAction(.openTrackTab)
                    } label: {
                        seasonRow(season)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("genui.season.\(season.id)")
                }
            }

        case let .areaList(_, title, areas):
            Section(title) {
                ForEach(areas) { area in
                    Button {
                        onAction(.openArea(area))
                    } label: {
                        AreaSummaryRow(
                            area: area,
                            isFavorite: model.isFavorite(area.id),
                            isOffline: model.isSavedOffline(area.id)
                        )
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("genui.area.\(area.id)")
                }
            }
        }
    }

    // MARK: - Subcomponenten

    private func sectionCountHeader(title: String, shown: Int, total: Int) -> some View {
        HStack {
            Text(title)
            if total > shown {
                Spacer(minLength: 8)
                Text("\(shown) van \(total)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private func originNoticeRow(_ notice: MountainOriginNotice) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "location.slash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text(notice.message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Wijzig start") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onAction(.adjustRouteStart(to: notice.adjustTarget, max: notice.adjustDifficulty))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .accessibilityIdentifier("genui.adjustStartButton")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.secondary.opacity(0.08), in: .rect(cornerRadius: 10))
    }

    @ViewBuilder
    private func routeActionContent(
        from: RouteEndpoint,
        to: RouteEndpoint,
        maxDifficulty: MaxDifficulty,
        outcome: RoutePlanOutcome,
        originNotice: MountainOriginNotice?
    ) -> some View {
        let mins = max(1, Int(((outcome.result?.seconds ?? 0) / 60.0).rounded()))
        let legs = outcome.legs ?? []
        let liftCount = legs.filter { $0.kind == "lift" }.count
        let runCount = legs.filter { $0.kind == "run" }.count
        let totalMeters = legs.reduce(0.0) { $0 + $1.meters }
        let convention = model.activeArea?.rc ?? .europe

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(from.label) → \(to.label)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(routeSubtitle(liftCount: liftCount, runCount: runCount, meters: totalMeters, maxDifficulty: maxDifficulty, convention: convention))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text("~\(mins) min")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }

            if let originNotice {
                originNoticeRow(originNotice)
            }

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onAction(.startRoute(from: from, to: to, max: maxDifficulty))
            } label: {
                Label("Start route op kaart", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.regular)
            .accessibilityIdentifier("genui.startRouteButton")
        }
        .padding(.vertical, 4)
    }

    private func routeSubtitle(
        liftCount: Int,
        runCount: Int,
        meters: Double,
        maxDifficulty: MaxDifficulty,
        convention: RunConvention
    ) -> String {
        var parts: [String] = []
        if liftCount > 0 {
            parts.append("\(liftCount) \(liftCount == 1 ? "lift" : "liften")")
        }
        if runCount > 0 {
            parts.append("\(runCount) \(runCount == 1 ? "piste" : "pistes")")
        }
        if meters > 0 {
            parts.append(TrackAnalyzer.formatDistance(meters))
        }
        parts.append(MountainLocalPlanner.difficultyPreferenceLabel(maxDifficulty, convention: convention))
        return parts.joined(separator: " · ")
    }

    private func placeActionRow(
        item: PlaceDistanceItem,
        showRouteButton: Bool,
        routeDifficulty: MaxDifficulty
    ) -> some View {
        let poi = item.poi
        let subtitleParts: [String] = {
            var p: [String] = []
            if let dist = item.distanceMeters {
                p.append(MountainLocalPlanner.formatShortDistance(dist))
            }
            if let near = poi.near, !near.isEmpty {
                p.append(near)
            }
            if let ele = poi.ele {
                p.append("\(ele) m")
            }
            return p
        }()

        return HStack(spacing: 10) {
            Button {
                onAction(.openPoi(poi))
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: PoiSymbol.systemName(for: poi.kind))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PoiSymbol.color(for: poi.kind, dark: colorScheme == .dark))
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(poi.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if !subtitleParts.isEmpty {
                            Text(subtitleParts.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("genui.poi.\(poi.id)")

            if showRouteButton {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    let target = RouteEndpoint(label: poi.name, lon: poi.lon, lat: poi.lat)
                    if let origin = model.resolvedMountainOrigin() {
                        onAction(.startRoute(from: origin.endpoint, to: target, max: routeDifficulty))
                    } else {
                        onAction(.adjustRouteStart(to: target, max: routeDifficulty))
                    }
                } label: {
                    Label("Route", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Route naar \(poi.name)")
                .accessibilityIdentifier("genui.poiRoute.\(poi.id)")
            }
        }
        .padding(.vertical, 2)
    }

    private func skiDayRow(_ item: SkiDayHighlightItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.skiing.downhill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let badge = item.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: .capsule)
                    }
                }
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }

    private func seasonRow(_ season: SkiSeasonSummary) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Seizoen \(season.id)")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text("\(season.dayCount) \(season.dayCount == 1 ? "skidag" : "skidagen") · \(TrackAnalyzer.formatDistance(season.totalMeters)) · \(Int(season.totalVertical.rounded())) m ↓")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if season.topSpeed > 0 {
                Text(TrackAnalyzer.formatKmh(season.topSpeed))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }
}

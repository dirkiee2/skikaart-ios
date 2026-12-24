import MapKit
import SwiftUI
import UIKit

/// Uitgebreid dagoverzicht wanneer de gebruiker op een opgenomen dag tikt:
/// routepreview, "Bekijk dag op de kaart", volledige statistieken, gegroepeerde pistes & liften en chronologische tijdlijn.
struct SkiDayDetailView: View {
    @Bindable var model: AppModel
    let date: String
    @State private var postcard: DayPostcard?

    @Environment(\.dismiss) private var dismiss
    @State private var dayData: TrackDayData?
    @State private var resolvedAreaId: String?
    @State private var matches: [String: TrackSegmentMatch] = [:]
    @State private var isLoading = true
    @State private var isMatching = false
    @State private var confirmDelete = false
    @State private var replay = SkiDayReplayState()
    @State private var inlineCamera: MapCameraPosition = .automatic
    @State private var showFullScreenReplay = false
    @State private var areaProgress: (skied: Int, total: Int)?

    private var isToday: Bool {
        date == TrackAnalyzer.todayDateString()
    }

    private var isRecordingThisDay: Bool {
        isToday && model.track.isRecording
    }

    private var effectiveData: TrackDayData? {
        if isToday && (model.track.isRecording || !model.track.livePoints.isEmpty) {
            let liveStats = model.track.liveStats
            return TrackDayData(
                date: date,
                areaId: resolvedAreaId ?? model.track.liveAreaId,
                locationName: model.track.liveLocationName,
                source: model.track.liveSource,
                points: model.track.livePoints,
                stats: liveStats
            )
        }
        return dayData
    }

    private var effectiveMatches: [String: TrackSegmentMatch] {
        if isToday && !model.trackMatches.isEmpty && matches.isEmpty {
            return model.trackMatches
        }
        return matches
    }

    private var resolvedAreaName: String? {
        let id = resolvedAreaId ?? effectiveData?.areaId
        return id.flatMap { model.area(byId: $0)?.n } ?? effectiveData?.locationName
    }

    private var sourceSubtitle: String? {
        switch effectiveData?.source {
        case "slopes": return "Geïmporteerd uit Slopes"
        case "gpx": return "Geïmporteerd uit GPX"
        case "fit": return "Geïmporteerd uit Garmin FIT"
        default: return nil
        }
    }

    var body: some View {
        List {
            if isLoading && effectiveData == nil {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Skidag laden…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let data = effectiveData, data.stats.points.count >= 2 {
                routePreviewSection(data: data)
                statsSection(data: data)
                SkiDayRecordsSection(records: SkiRecords.held(on: date, days: model.track.daySummaries.values))
                SkiDayElevationSection(stats: data.stats)
                SkiDayHealthSection(stats: data.stats, matches: effectiveMatches)
                SkiDayTimeSection(split: SkiDayInsights.timeSplit(data.stats))
                SkiDayColorsSection(shares: SkiDayInsights.colorShares(runs: data.stats.runs, matches: effectiveMatches))
                bestRunsSection(data: data)
                SkiDayComparisonSection(
                    comparison: SkiDayInsights.comparison(date: date, stats: data.stats, summaries: model.track.daySummaries),
                    recording: isRecordingThisDay
                )
                if let areaProgress {
                    SkiDayAreaSection(areaName: resolvedAreaName, skied: areaProgress.skied, total: areaProgress.total)
                }
                groupedRunsSection(data: data)
                groupedLiftsSection(data: data)
                timelineSection(data: data)
            } else {
                Section {
                    ContentUnavailableView(
                        "Geen spoorgegevens",
                        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                        description: Text("Voor deze dag zijn te weinig GPS-punten vastgelegd om een overzicht te tonen.")
                    )
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle(SkiDayDateFormatter.longDate(date))
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $postcard) { card in DayPostcardSheet(card: card) }
        .toolbar {
            if let data = effectiveData, data.stats.points.count >= 2 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        postcard = DayPostcard(date: SkiDayDateFormatter.longDate(date), stats: data.stats)
                    } label: {
                        Label("Deel je skidag", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("dayDetail.share")
                }
            }
            if !isRecordingThisDay && effectiveData != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Verwijder deze dag")
                    .accessibilityIdentifier("dayDetail.deleteButton")
                }
            }
        }
        .confirmationDialog(
            "Opgenomen dag verwijderen?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Verwijder dag", role: .destructive) {
                Task {
                    replay.pause()
                    if model.viewingTrackDate == date {
                        model.closeRecordedDayOnMap()
                    }
                    await model.track.deleteDay(date)
                    dismiss()
                }
            }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Het GPS-spoor en de statistieken van \(SkiDayDateFormatter.longDate(date).lowercased()) worden van dit toestel verwijderd.")
        }
        .fullScreenCover(isPresented: $showFullScreenReplay) {
            if let data = effectiveData {
                SkiDayFullScreenReplayView(
                    title: SkiDayDateFormatter.longDate(date),
                    areaName: resolvedAreaName,
                    points: data.stats.points,
                    segments: data.stats.timelineSegments,
                    matches: effectiveMatches,
                    replay: replay
                ) {
                    model.showRecordedDayOnMap(
                        dayData: data,
                        matches: effectiveMatches,
                        colorMode: replay.colorMode,
                        resolvedAreaId: resolvedAreaId
                    )
                }
            }
        }
        .task(id: date) {
            await loadAndMatch()
        }
        .onChange(of: model.track.liveStats.points.count) { _, _ in
            guard isToday, let data = effectiveData else { return }
            syncReplayData(data)
        }
        .onChange(of: model.track.liveStats.timelineSegments.count) { _, _ in
            guard isToday else { return }
            if let data = effectiveData {
                syncReplayData(data)
            }
            Task { await refreshMatchesIfNeeded() }
        }
        .onDisappear {
            replay.pause()
        }
    }

    // MARK: - Secties

    @ViewBuilder
    private func routePreviewSection(data: TrackDayData) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: resolvedAreaName != nil ? "mountain.2.fill" : "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(resolvedAreaName ?? "GPS-opname")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let sourceSubtitle, !isRecordingThisDay {
                            Text(sourceSubtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if let span = timeRangeText(stats: data.stats) {
                        Text(span)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                // Schakelaar tussen pistekleuren + liften en snelheidsverloop (groen -> rood)
                Picker("Kleurweergave", selection: $replay.colorMode) {
                    ForEach(TrackColorMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("dayDetail.colorModePicker")

                // Live kaart met pistekleuren, liften of snelheidsverloop + geanimeerde skiër-cursor
                SkiDayRouteMapView(
                    points: data.stats.points,
                    segments: data.stats.timelineSegments,
                    matches: effectiveMatches,
                    replay: replay,
                    interactive: false,
                    cameraPosition: $inlineCamera
                )
                .frame(height: 240)
                .clipShape(.rect(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showFullScreenReplay = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .frame(width: 48, height: 48)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .padding(10)
                    .accessibilityLabel("Vergroot interactieve kaart")
                }
                .contentShape(.rect(cornerRadius: 14))
                .onTapGesture {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showFullScreenReplay = true
                }
                .accessibilityLabel("Kaart van je skidag. Tik om de schermvullende interactieve kaart te openen.")

                SkiDayColorLegend(mode: replay.colorMode, maxSpeedKmh: replay.maxSpeedKmh)

                Divider()

                // Interactieve chronologische tijdlijn met Play/Pauze, vorig/volgend en snelheidskeuze
                SkiDayReplayDeck(
                    replay: replay,
                    matches: effectiveMatches,
                    onExpandFullScreen: {
                        showFullScreenReplay = true
                    }
                )

                VStack(spacing: 8) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showFullScreenReplay = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.circle.fill")
                            Text("Interactieve kaart & afspelen")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("dayDetail.interactiveReplayButton")

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        replay.pause()
                        model.showRecordedDayOnMap(
                            dayData: data,
                            matches: effectiveMatches,
                            colorMode: replay.colorMode,
                            resolvedAreaId: resolvedAreaId
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "map.fill")
                            Text("Bekijk op de pistekaart")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .accessibilityIdentifier("dayDetail.showOnMapButton")
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func statsSection(data: TrackDayData) -> some View {
        let s = data.stats
        Section {
            if s.hasSkiActivity {
                VStack(spacing: 12) {
                    HStack {
                        MetricColumn(label: "Afdalingen", value: "\(s.runs.count)")
                        Divider()
                        MetricColumn(label: "Skiën", value: TrackAnalyzer.formatDistance(s.skiMeters))
                        Divider()
                        MetricColumn(label: "Hoogte ↓", value: PisteFormat.altitude(s.vertical))
                    }
                    Divider()
                    HStack {
                        MetricColumn(label: "Topsnelheid", value: TrackAnalyzer.formatKmh(s.effectiveTopSpeed))
                        Divider()
                        MetricColumn(label: "Liften", value: "\(s.lifts.count)")
                        Divider()
                        MetricColumn(label: "Op de latten", value: TrackAnalyzer.formatDuration(s.skiSeconds))
                    }
                    Divider()
                    HStack {
                        MetricColumn(label: "Totaal afstand", value: TrackAnalyzer.formatDistance(s.totalMeters))
                        Divider()
                        MetricColumn(label: "Gem. snelheid", value: TrackAnalyzer.formatKmh(s.avgMovingSpeed))
                        Divider()
                        MetricColumn(
                            label: "Hoogste punt",
                            value: s.maxAlt.map { PisteFormat.altitude($0) } ?? "–"
                        )
                    }
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 12) {
                    HStack {
                        MetricColumn(label: "Afstand", value: TrackAnalyzer.formatDistance(s.totalMeters))
                        Divider()
                        MetricColumn(label: "Topsnelheid", value: TrackAnalyzer.formatKmh(s.effectiveTopSpeed))
                        Divider()
                        MetricColumn(label: "Duur", value: TrackAnalyzer.formatDuration(s.effectiveDurationSeconds))
                    }
                    Divider()
                    HStack {
                        MetricColumn(label: "Gem. snelheid", value: TrackAnalyzer.formatKmh(s.avgMovingSpeed))
                        Divider()
                        MetricColumn(
                            label: "Hoogste punt",
                            value: s.maxAlt.map { PisteFormat.altitude($0) } ?? "–"
                        )
                        Divider()
                        MetricColumn(label: "GPS-punten", value: "\(s.points.count)")
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Statistieken")
        } footer: {
            if !s.hasSkiActivity {
                Text("Afdalingen en liften worden automatisch herkend zodra je minstens 30 m daalt of 40 m stijgt.")
            }
        }
    }

    @ViewBuilder
    private func bestRunsSection(data: TrackDayData) -> some View {
        let best = SkiDayInsights.bestRuns(data.stats.runs)
        if !best.isEmpty {
            Section("Beste afdalingen") {
                ForEach(best) { item in
                    let match = effectiveMatches[item.segment.id]
                    Button {
                        replay.pause()
                        model.showTrackSegmentOnMap(
                            item.segment,
                            in: data,
                            match: match,
                            matches: effectiveMatches,
                            colorMode: replay.colorMode,
                            resolvedAreaId: resolvedAreaId
                        )
                    } label: {
                        BestRunRow(run: item, name: match.map { $0.name == $0.ref ? "Piste \($0.ref)" : $0.name })
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("dayDetail.best.\(item.id)")
                }
            }
        }
    }

    @ViewBuilder
    private func groupedRunsSection(data: TrackDayData) -> some View {
        let grouped = aggregatedRuns(in: data)
        if !grouped.isEmpty {
            Section {
                ForEach(grouped) { item in
                    Button {
                        replay.pause()
                        model.showMatchedItemOnMap(
                            match: item.match,
                            dayData: data,
                            matches: effectiveMatches,
                            colorMode: replay.colorMode,
                            resolvedAreaId: resolvedAreaId
                        )
                    } label: {
                        HStack(spacing: 12) {
                            if let hex = item.match.colorHex, let shape = item.match.shape {
                                PisteBadge(
                                    label: item.match.ref.isEmpty ? "P" : item.match.ref,
                                    colorHex: hex,
                                    shape: shape,
                                    accessibilityText: item.match.difficultyLabel ?? "Piste"
                                )
                            } else {
                                Image(systemName: "figure.skiing.downhill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 28, height: 28)
                                    .background(Color.accentColor.opacity(0.12), in: .circle)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.match.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(
                                    "\(item.count)× · \(TrackAnalyzer.formatDistance(item.totalMeters)) · \(PisteFormat.altitude(item.totalVertical)) ↓ · max \(TrackAnalyzer.formatKmh(item.topSpeed))"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                            }

                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 2)
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Genomen pistes (\(grouped.count))")
            }
        }
    }

    @ViewBuilder
    private func groupedLiftsSection(data: TrackDayData) -> some View {
        let grouped = aggregatedLifts(in: data)
        if !grouped.isEmpty {
            Section {
                ForEach(grouped) { item in
                    Button {
                        replay.pause()
                        model.showMatchedItemOnMap(
                            match: item.match,
                            dayData: data,
                            matches: effectiveMatches,
                            colorMode: replay.colorMode,
                            resolvedAreaId: resolvedAreaId
                        )
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: LiftSymbol.systemName(for: item.match.liftType ?? "chair_lift"))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28, height: 28)
                                .background(Color.accentColor.opacity(0.12), in: .circle)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.match.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                let mins = max(1, Int((item.totalSeconds / 60.0).rounded()))
                                let typePrefix = item.match.typeLabel.map { "\($0) · " } ?? ""
                                Text("\(item.count)× · \(typePrefix)\(PisteFormat.altitude(item.totalVertical)) ↑ · \(mins) min")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 2)
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Genomen liften (\(grouped.count))")
            }
        }
    }

    @ViewBuilder
    private func timelineSection(data: TrackDayData) -> some View {
        let segments = data.stats.timelineSegments
        if !segments.isEmpty {
            let runIndexMap = Dictionary(
                uniqueKeysWithValues: data.stats.runs.enumerated().map { ($0.element.id, $0.offset + 1) }
            )
            Section {
                ForEach(segments) { seg in
                    let match = effectiveMatches[seg.id]
                    HStack(spacing: 10) {
                        Button {
                            replay.pause()
                            model.showTrackSegmentOnMap(
                                seg,
                                in: data,
                                match: match,
                                matches: effectiveMatches,
                                colorMode: replay.colorMode,
                                resolvedAreaId: resolvedAreaId
                            )
                        } label: {
                            TrackTimelineRow(
                                segment: seg,
                                runNumber: runIndexMap[seg.id],
                                match: match
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dayDetail.timeline.\(seg.id)")

                        Button {
                            syncReplayData(data)
                            replay.jumpToSegment(seg, startPlaying: true)
                            showFullScreenReplay = true
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 48, height: 48)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Speel dit onderdeel af op de kaart")
                    }
                }
            } header: {
                HStack {
                    Text("Chronologische tijdlijn")
                    if isMatching {
                        Spacer()
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
            } footer: {
                Text("Tik op een piste of lift voor de Skikaart-pistekaart, of tik op de afspeelknop om dat stuk op de interactieve kaart af te spelen.")
            }
        }
    }

    // MARK: - Laden & aggregeren

    private func loadAndMatch() async {
        isLoading = true
        let loaded = await model.track.loadDaySnapshot(date)
        dayData = loaded
        resolvedAreaId = loaded.areaId
        syncReplayData(loaded)
        isLoading = false
        await refreshMatchesIfNeeded()
    }

    private func syncReplayData(_ data: TrackDayData) {
        replay.configure(
            points: data.stats.points,
            segments: data.stats.timelineSegments,
            stats: data.stats
        )
        inlineCamera = .region(replay.fitRegion)
    }

    private func refreshMatchesIfNeeded() async {
        guard let data = effectiveData else { return }
        isMatching = true
        let result = await model.matchSegments(for: data)
        resolvedAreaId = result.areaId ?? data.areaId
        matches = result.matches
        isMatching = false
        if let resolvedAreaId { areaProgress = await model.areaProgress(resolvedAreaId) }
    }

    private struct AggregatedSegment: Identifiable {
        var id: String { match.key }
        let match: TrackSegmentMatch
        let count: Int
        let totalMeters: Double
        let totalVertical: Double
        let topSpeed: Double
        let totalSeconds: Double
        let firstT: Double
    }

    private func aggregatedRuns(in data: TrackDayData) -> [AggregatedSegment] {
        var bucket: [String: (match: TrackSegmentMatch, count: Int, meters: Double, vert: Double, top: Double, secs: Double, firstT: Double)] = [:]
        for seg in data.stats.runs {
            guard let m = effectiveMatches[seg.id], m.kind == "run" else { continue }
            let secs = max(0, (seg.endT - seg.startT) / 1000.0)
            if var cur = bucket[m.key] {
                cur.count += 1
                cur.meters += seg.meters
                cur.vert += seg.vertical
                cur.top = max(cur.top, seg.topSpeed)
                cur.secs += secs
                bucket[m.key] = cur
            } else {
                bucket[m.key] = (m, 1, seg.meters, seg.vertical, seg.topSpeed, secs, seg.startT)
            }
        }
        return bucket.values
            .map { AggregatedSegment(match: $0.match, count: $0.count, totalMeters: $0.meters, totalVertical: $0.vert, topSpeed: $0.top, totalSeconds: $0.secs, firstT: $0.firstT) }
            .sorted { ($0.count != $1.count) ? ($0.count > $1.count) : ($0.firstT < $1.firstT) }
    }

    private func aggregatedLifts(in data: TrackDayData) -> [AggregatedSegment] {
        var bucket: [String: (match: TrackSegmentMatch, count: Int, meters: Double, vert: Double, top: Double, secs: Double, firstT: Double)] = [:]
        for seg in data.stats.lifts {
            guard let m = effectiveMatches[seg.id], m.kind == "lift" else { continue }
            let secs = max(0, (seg.endT - seg.startT) / 1000.0)
            if var cur = bucket[m.key] {
                cur.count += 1
                cur.meters += seg.meters
                cur.vert += seg.vertical
                cur.secs += secs
                bucket[m.key] = cur
            } else {
                bucket[m.key] = (m, 1, seg.meters, seg.vertical, 0, secs, seg.startT)
            }
        }
        return bucket.values
            .map { AggregatedSegment(match: $0.match, count: $0.count, totalMeters: $0.meters, totalVertical: $0.vert, topSpeed: $0.top, totalSeconds: $0.secs, firstT: $0.firstT) }
            .sorted { ($0.count != $1.count) ? ($0.count > $1.count) : ($0.firstT < $1.firstT) }
    }

    private func timeRangeText(stats: DayStats) -> String? {
        guard let start = stats.startT, let end = stats.endT else { return nil }
        return "\(SkiDayDateFormatter.time(start)) – \(SkiDayDateFormatter.time(end))"
    }
}

/// Gedeelde rijweergave voor één afdaling of liftrit in de tijdlijn (gebruikt in zowel `TrackView` als `SkiDayDetailView`).
struct TrackTimelineRow: View {
    let segment: TrackSegment
    let runNumber: Int?
    let match: TrackSegmentMatch?

    var body: some View {
        HStack(spacing: 12) {
            if segment.kind == .run {
                if let match, let colorHex = match.colorHex, let shape = match.shape {
                    PisteBadge(
                        label: match.ref.isEmpty ? "P" : match.ref,
                        colorHex: colorHex,
                        shape: shape,
                        accessibilityText: match.difficultyLabel ?? "Piste"
                    )
                } else {
                    Text("\(runNumber ?? 1)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.secondary.opacity(0.14), in: .circle)
                }
            } else {
                Image(systemName: LiftSymbol.systemName(for: match?.liftType ?? "chair_lift"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color.accentColor.opacity(0.12), in: .circle)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if segment.kind == .lift {
                        Text("↑")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }

    private var title: String {
        if let match { return match.name }
        if segment.kind == .lift { return "Liftrit" }
        return "Afdaling \(runNumber ?? 1)"
    }

    private var subtitle: String {
        let time = SkiDayDateFormatter.time(segment.startT)
        if segment.kind == .lift {
            let mins = max(1, Int(((segment.endT - segment.startT) / 60_000.0).rounded()))
            let vert = PisteFormat.altitude(segment.vertical)
            if let typeLabel = match?.typeLabel {
                return "\(time) · \(typeLabel) · \(vert) ↑ · \(mins) min"
            }
            return "\(time) · \(vert) ↑ · \(mins) min"
        }
        let dist = TrackAnalyzer.formatDistance(segment.meters)
        let vert = PisteFormat.altitude(segment.vertical)
        let duration = TrackAnalyzer.formatDuration((segment.endT - segment.startT) / 1000)
        let average = Int((SkiDayInsights.averageSpeed(segment) * 3.6).rounded())
        let top = TrackAnalyzer.formatKmh(segment.topSpeed)
        return "\(time) · \(dist) · \(vert) ↓\n\(duration) · gem. \(average) · max \(top)"
    }
}

/// Datum- en tijdformatters in het Nederlands voor Skidag-schermen en kaartbanners.
enum SkiDayDateFormatter {
    static func time(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000.0))
    }

    static func longDate(_ iso: String) -> String {
        let inFmt = DateFormatter()
        inFmt.dateFormat = "yyyy-MM-dd"
        guard let date = inFmt.date(from: iso) else { return iso }
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "nl_NL")
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: Date())
        outFmt.dateFormat = sameYear ? "EEEE d MMMM" : "EEEE d MMMM yyyy"
        let text = outFmt.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func shortDate(_ iso: String) -> String {
        if iso == TrackAnalyzer.todayDateString() {
            return "Vandaag"
        }
        let inFmt = DateFormatter()
        inFmt.dateFormat = "yyyy-MM-dd"
        guard let date = inFmt.date(from: iso) else { return iso }
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "nl_NL")
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: Date())
        outFmt.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        return outFmt.string(from: date)
    }
}

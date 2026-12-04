import SwiftUI
import UIKit

/// Uitgebreid dagoverzicht wanneer de gebruiker op een opgenomen dag tikt:
/// routepreview, "Bekijk dag op de kaart", volledige statistieken, gegroepeerde pistes & liften en chronologische tijdlijn.
struct SkiDayDetailView: View {
    @Bindable var model: AppModel
    let date: String

    @Environment(\.dismiss) private var dismiss
    @State private var dayData: TrackDayData?
    @State private var resolvedAreaId: String?
    @State private var matches: [String: TrackSegmentMatch] = [:]
    @State private var isLoading = true
    @State private var isMatching = false
    @State private var confirmDelete = false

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
                points: model.track.livePoints,
                stats: liveStats,
                trackGeoJSON: TrackAnalyzer.geoJSON(for: liveStats.points)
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
        return id.flatMap { model.area(byId: $0)?.n }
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
        .toolbar {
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
        .task(id: date) {
            await loadAndMatch()
        }
        .onChange(of: model.track.liveStats.timelineSegments.count) { _, _ in
            guard isToday else { return }
            Task { await refreshMatchesIfNeeded() }
        }
    }

    // MARK: - Secties

    @ViewBuilder
    private func routePreviewSection(data: TrackDayData) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Label(resolvedAreaName ?? "GPS-opname", systemImage: resolvedAreaName != nil ? "mountain.2.fill" : "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let span = timeRangeText(stats: data.stats) {
                        Text(span)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                SkiDayRouteCanvas(
                    points: data.stats.points,
                    segments: data.stats.timelineSegments,
                    matches: effectiveMatches
                )
                .frame(height: 150)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    model.showRecordedDayOnMap(dayData: data, resolvedAreaId: resolvedAreaId)
                } label: {
                    Label("Bekijk hele dag op de kaart", systemImage: "map.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .accessibilityIdentifier("dayDetail.showOnMapButton")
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
                        MetricColumn(label: "Hoogte ↓", value: "\(Int(s.vertical.rounded())) m")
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
                            value: s.maxAlt.map { "\(Int($0.rounded())) m" } ?? "–"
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
                            value: s.maxAlt.map { "\(Int($0.rounded())) m" } ?? "–"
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
    private func groupedRunsSection(data: TrackDayData) -> some View {
        let grouped = aggregatedRuns(in: data)
        if !grouped.isEmpty {
            Section {
                ForEach(grouped) { item in
                    Button {
                        model.showMatchedItemOnMap(match: item.match, dayData: data, resolvedAreaId: resolvedAreaId)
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
                                    "\(item.count)× · \(TrackAnalyzer.formatDistance(item.totalMeters)) · \(Int(item.totalVertical.rounded())) m ↓ · max \(TrackAnalyzer.formatKmh(item.topSpeed))"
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
                        model.showMatchedItemOnMap(match: item.match, dayData: data, resolvedAreaId: resolvedAreaId)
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
                                Text("\(item.count)× · \(typePrefix)\(Int(item.totalVertical.rounded())) m ↑ · \(mins) min")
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
                    Button {
                        model.showTrackSegmentOnMap(seg, in: data, match: match, resolvedAreaId: resolvedAreaId)
                    } label: {
                        TrackTimelineRow(
                            segment: seg,
                            runNumber: runIndexMap[seg.id],
                            match: match
                        )
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("dayDetail.timeline.\(seg.id)")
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
                Text("Tik op een piste, lift of onderdeel om dat stuk direct op de kaart te zien.")
            }
        }
    }

    // MARK: - Laden & aggregeren

    private func loadAndMatch() async {
        isLoading = true
        let loaded = await model.track.loadDaySnapshot(date)
        dayData = loaded
        resolvedAreaId = loaded.areaId
        isLoading = false
        await refreshMatchesIfNeeded()
    }

    private func refreshMatchesIfNeeded() async {
        guard let data = effectiveData else { return }
        isMatching = true
        let result = await model.matchSegments(for: data)
        resolvedAreaId = result.areaId ?? data.areaId
        matches = result.matches
        isMatching = false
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

/// Compacte schematische routepreview van het dagspoor met kleurcodering voor herkende pistes en gestippelde liften.
private struct SkiDayRouteCanvas: View {
    let points: [TrackPoint]
    let segments: [TrackSegment]
    let matches: [String: TrackSegmentMatch]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.secondary.opacity(0.08))

            Canvas { context, size in
                guard points.count >= 2 else { return }

                var minLon = points[0].lon
                var maxLon = points[0].lon
                var minLat = points[0].lat
                var maxLat = points[0].lat
                for p in points {
                    minLon = min(minLon, p.lon)
                    maxLon = max(maxLon, p.lon)
                    minLat = min(minLat, p.lat)
                    maxLat = max(maxLat, p.lat)
                }

                let midLatRad = ((minLat + maxLat) / 2.0) * Double.pi / 180.0
                let cosLat = max(0.2, cos(midLatRad))
                let spanX = max(0.0005, (maxLon - minLon) * cosLat)
                let spanY = max(0.0005, maxLat - minLat)

                let pad: CGFloat = 18
                let usableW = max(1, size.width - pad * 2)
                let usableH = max(1, size.height - pad * 2)
                let scale = min(usableW / CGFloat(spanX), usableH / CGFloat(spanY))
                let drawnW = CGFloat(spanX) * scale
                let drawnH = CGFloat(spanY) * scale
                let offsetX = (size.width - drawnW) / 2.0
                let offsetY = (size.height - drawnH) / 2.0

                func project(_ p: TrackPoint) -> CGPoint {
                    let x = CGFloat((p.lon - minLon) * cosLat) * scale + offsetX
                    let y = CGFloat(maxLat - p.lat) * scale + offsetY
                    return CGPoint(x: x, y: y)
                }

                // 1. Basisspoor (splitst bij pauzes > 5 min)
                var basePath = Path()
                var started = false
                for idx in 0..<points.count {
                    let pt = project(points[idx])
                    if idx > 0 && (points[idx].t - points[idx - 1].t) > 300_000 {
                        started = false
                    }
                    if !started {
                        basePath.move(to: pt)
                        started = true
                    } else {
                        basePath.addLine(to: pt)
                    }
                }
                context.stroke(
                    basePath,
                    with: .color(segments.isEmpty ? Color.accentColor : Color.secondary.opacity(0.35)),
                    style: StrokeStyle(lineWidth: segments.isEmpty ? 3.0 : 2.0, lineCap: .round, lineJoin: .round)
                )

                // 2. Afdalingen en liften eroverheen in kleur
                for seg in segments {
                    guard seg.from >= 0, seg.to < points.count, seg.from < seg.to else { continue }
                    var segPath = Path()
                    segPath.move(to: project(points[seg.from]))
                    for idx in (seg.from + 1)...seg.to {
                        segPath.addLine(to: project(points[idx]))
                    }
                    if seg.kind == .lift {
                        context.stroke(
                            segPath,
                            with: .color(.secondary.opacity(0.75)),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: [4, 4])
                        )
                    } else {
                        let color: Color = {
                            if let hex = matches[seg.id]?.colorHex {
                                return Color(hex: hex)
                            }
                            return Color.accentColor
                        }()
                        context.stroke(
                            segPath,
                            with: .color(color),
                            style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                        )
                    }
                }

                // 3. Start- en eindpunt
                if let first = points.first {
                    let p = project(first)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(.green))
                    context.stroke(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(.white), lineWidth: 1.5)
                }
                if let last = points.last {
                    let p = project(last)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(.red))
                    context.stroke(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(.white), lineWidth: 1.5)
                }
            }
        }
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

    private var title: String {
        if let match { return match.name }
        if segment.kind == .lift { return "Liftrit" }
        return "Afdaling \(runNumber ?? 1)"
    }

    private var subtitle: String {
        let time = SkiDayDateFormatter.time(segment.startT)
        if segment.kind == .lift {
            let mins = max(1, Int(((segment.endT - segment.startT) / 60_000.0).rounded()))
            let vert = Int(segment.vertical.rounded())
            if let typeLabel = match?.typeLabel {
                return "\(time) · \(typeLabel) · \(vert) m ↑ · \(mins) min"
            }
            return "\(time) · \(vert) m ↑ · \(mins) min"
        }
        let dist = TrackAnalyzer.formatDistance(segment.meters)
        let vert = Int(segment.vertical.rounded())
        let speed = TrackAnalyzer.formatKmh(segment.topSpeed)
        return "\(time) · \(dist) · \(vert) m ↓ · max \(speed)"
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
        outFmt.dateFormat = "EEEE d MMMM"
        return outFmt.string(from: date).capitalized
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
        outFmt.dateFormat = "d MMM"
        return outFmt.string(from: date)
    }
}

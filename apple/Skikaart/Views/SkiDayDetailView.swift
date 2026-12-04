import MapKit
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
                locationName: model.track.liveLocationName,
                source: model.track.liveSource,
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
        return id.flatMap { model.area(byId: $0)?.n } ?? effectiveData?.locationName
    }

    private var sourceSubtitle: String? {
        switch effectiveData?.source {
        case "slopes": return "Geïmporteerd uit Slopes"
        case "gpx": return "Geïmporteerd uit GPX"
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

                SkiDayRouteMapPreview(
                    points: data.stats.points,
                    segments: data.stats.timelineSegments,
                    matches: effectiveMatches
                )
                .frame(height: 210)
                .clipShape(.rect(cornerRadius: 14))
                .contentShape(.rect(cornerRadius: 14))
                .onTapGesture {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    model.showRecordedDayOnMap(dayData: data, resolvedAreaId: resolvedAreaId)
                }
                .accessibilityLabel("Kaartvoorbeeld van de opgenomen route")
                .accessibilityAddTraits(.isButton)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    model.showRecordedDayOnMap(dayData: data, resolvedAreaId: resolvedAreaId)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "map.fill")
                        Text("Bekijk hele dag op de kaart")
                    }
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

/// Echte interactievrije Apple MapKit-kaartpreview van de opgenomen route (wegen/bergen, gekleurde afdalingen, liften en start/eindpunt).
private struct SkiDayRouteMapPreview: View {
    let points: [TrackPoint]
    let segments: [TrackSegment]
    let matches: [String: TrackSegmentMatch]

    @Environment(\.colorScheme) private var colorScheme

    private var mapIdentity: String {
        "\(points.count)-\(Int(points.first?.t ?? 0))-\(Int(points.last?.t ?? 0))-\(segments.count)"
    }

    private var region: MKCoordinateRegion {
        guard !points.isEmpty else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 47.0, longitude: 10.3),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }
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
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0,
            longitude: (minLon + maxLon) / 2.0
        )
        let latDelta = max(0.004, (maxLat - minLat) * 1.45)
        let lonDelta = max(0.005, (maxLon - minLon) * 1.45)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }

    /// Splitst het GPS-spoor op lange pauzes (> 5 min) in losse polylines.
    private var sessionPolylines: [[CLLocationCoordinate2D]] {
        guard points.count >= 2 else { return [] }
        var lines: [[CLLocationCoordinate2D]] = []
        var current: [CLLocationCoordinate2D] = [CLLocationCoordinate2D(latitude: points[0].lat, longitude: points[0].lon)]
        for idx in 1..<points.count {
            let gap = points[idx].t - points[idx - 1].t
            let coord = CLLocationCoordinate2D(latitude: points[idx].lat, longitude: points[idx].lon)
            if gap > 300_000 {
                if current.count >= 2 { lines.append(current) }
                current = [coord]
            } else {
                current.append(coord)
            }
        }
        if current.count >= 2 {
            lines.append(current)
        }
        return lines
    }

    private func coordinates(for segment: TrackSegment) -> [CLLocationCoordinate2D] {
        guard segment.from >= 0, segment.to < points.count, segment.from < segment.to else { return [] }
        return (segment.from...segment.to).map {
            CLLocationCoordinate2D(latitude: points[$0].lat, longitude: points[$0].lon)
        }
    }

    private func runColor(for segment: TrackSegment) -> Color {
        if let hex = matches[segment.id]?.colorHex {
            return Color(hex: hex)
        }
        return Color.accentColor
    }

    var body: some View {
        let casingColor: Color = colorScheme == .dark ? Color.black.opacity(0.65) : Color.white.opacity(0.9)

        Map(initialPosition: .region(region), interactionModes: []) {
            ForEach(Array(sessionPolylines.enumerated()), id: \.offset) { _, coords in
                MapPolyline(coordinates: coords)
                    .stroke(
                        casingColor,
                        style: StrokeStyle(lineWidth: segments.isEmpty ? 7.0 : 4.5, lineCap: .round, lineJoin: .round)
                    )
                MapPolyline(coordinates: coords)
                    .stroke(
                        segments.isEmpty ? Color.accentColor : Color.secondary.opacity(0.55),
                        style: StrokeStyle(lineWidth: segments.isEmpty ? 4.0 : 2.5, lineCap: .round, lineJoin: .round)
                    )
            }

            ForEach(segments) { seg in
                let coords = coordinates(for: seg)
                if coords.count >= 2 {
                    if seg.kind == .lift {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                Color.secondary.opacity(0.85),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [5, 5])
                            )
                    } else {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                casingColor,
                                style: StrokeStyle(lineWidth: 7.0, lineCap: .round, lineJoin: .round)
                            )
                        MapPolyline(coordinates: coords)
                            .stroke(
                                runColor(for: seg),
                                style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
            }

            if let first = points.first {
                Annotation("Start", coordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 11, height: 11)
                        .overlay {
                            Circle().stroke(.white, lineWidth: 2)
                        }
                }
                .annotationTitles(.hidden)
            }

            if let last = points.last, points.count >= 2 {
                Annotation("Einde", coordinate: CLLocationCoordinate2D(latitude: last.lat, longitude: last.lon)) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 11, height: 11)
                        .overlay {
                            Circle().stroke(.white, lineWidth: 2)
                        }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .id(mapIdentity)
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
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: Date())
        outFmt.dateFormat = sameYear ? "EEEE d MMMM" : "EEEE d MMMM yyyy"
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
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: Date())
        outFmt.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        return outFmt.string(from: date)
    }
}

import MapKit
import Observation
import SwiftUI
import UIKit

/// Beheert de interactieve kaartweergave (pistekleuren vs. snelheidsverloop) en chronologische Play-afspeling voor één skidag.
@MainActor
@Observable
public final class SkiDayReplayState {
    public var colorMode: TrackColorMode = .piste
    public var progress: Double = 0.0
    public var isPlaying: Bool = false
    public var playbackSpeed: Double = 60.0
    public var followSkier: Bool = false
    public var isSatellite: Bool = false

    public private(set) var timeline = ReplayTimelineModel(points: [], segments: [])
    public private(set) var speedBuckets: [SpeedPolylineBucket] = []
    public private(set) var maxSpeedKmh: Double = 50.0
    public private(set) var sessionPolylines: [[CLLocationCoordinate2D]] = []
    public private(set) var fitRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 47.0, longitude: 10.3),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )

    public static let availableSpeeds: [Double] = [10, 30, 60, 180]

    private var dataSignature: String = ""
    private var playbackTask: Task<Void, Never>?
    private var lastHapticSegmentId: String?

    public init() {}

    /// Berekent tijdlijn, snelheidsbuckets en kaartgrenzen eenmalig per dag-dataset (nooit bij elk animatieframe).
    public func configure(points: [TrackPoint], segments: [TrackSegment], stats: DayStats) {
        let sig = "\(points.count)-\(Int(points.first?.t ?? 0))-\(Int(points.last?.t ?? 0))-\(segments.count)"
        guard sig != dataSignature else { return }
        dataSignature = sig

        let maxKmh = TrackSpeedGradient.scaleMaxKmh(for: stats)
        self.maxSpeedKmh = maxKmh
        self.timeline = ReplayTimelineModel(points: points, segments: segments)
        self.speedBuckets = TrackVisualization.speedBuckets(for: points, segments: segments, maxKmh: maxKmh)
        self.sessionPolylines = Self.buildSessionPolylines(points: points)
        self.fitRegion = Self.computeRegion(points: points)

        if progress > 1.0 || progress < 0.0 {
            progress = 0.0
        }
    }

    public var isReplayActive: Bool {
        isPlaying || (progress > 0.0005 && progress < 0.9995)
    }

    public var currentSample: ReplaySample? {
        timeline.sample(at: progress)
    }

    public var playbackSpeedLabel: String {
        "\(Int(playbackSpeed))×"
    }

    public func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    public func play() {
        guard !timeline.isEmpty else { return }
        if progress >= 0.995 {
            progress = 0.0
        }
        isPlaying = true
        playbackTask?.cancel()
        playbackTask = Task { [weak self] in
            var lastTick = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self, self.isPlaying else { break }
                let now = Date()
                let dt = min(0.15, max(0.0, now.timeIntervalSince(lastTick)))
                lastTick = now

                let total = max(1.0, self.timeline.totalCompressedSeconds)
                let delta = (dt * self.playbackSpeed) / total
                let next = self.progress + delta
                if next >= 1.0 {
                    self.progress = 1.0
                    self.isPlaying = false
                    break
                } else {
                    self.progress = next
                }
            }
        }
    }

    public func pause() {
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
    }

    public func reset() {
        pause()
        progress = 0.0
    }

    public func seek(to newProgress: Double, hapticOnSegmentChange: Bool = false) {
        let clamped = min(1.0, max(0.0, newProgress))
        progress = clamped
        if hapticOnSegmentChange {
            let segId = timeline.sample(at: clamped)?.activeSegment?.id
            if segId != lastHapticSegmentId {
                lastHapticSegmentId = segId
                if segId != nil {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
        }
    }

    public func jumpToSegment(_ segment: TrackSegment, startPlaying: Bool = false) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        progress = timeline.progress(for: segment)
        lastHapticSegmentId = segment.id
        if startPlaying {
            play()
        }
    }

    public func stepNextSegment() {
        if let next = timeline.nextSegment(after: progress) {
            jumpToSegment(next, startPlaying: isPlaying)
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            pause()
            progress = 1.0
        }
    }

    public func stepPreviousSegment() {
        if let prev = timeline.previousSegment(before: progress) {
            jumpToSegment(prev, startPlaying: isPlaying)
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            progress = 0.0
        }
    }

    public func cycleSpeed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let idx = Self.availableSpeeds.firstIndex(of: playbackSpeed) {
            playbackSpeed = Self.availableSpeeds[(idx + 1) % Self.availableSpeeds.count]
        } else {
            playbackSpeed = 60.0
        }
    }

    private static func buildSessionPolylines(points: [TrackPoint]) -> [[CLLocationCoordinate2D]] {
        guard points.count >= 2 else { return [] }
        var lines: [[CLLocationCoordinate2D]] = []
        var cur: [CLLocationCoordinate2D] = [CLLocationCoordinate2D(latitude: points[0].lat, longitude: points[0].lon)]
        for idx in 1..<points.count {
            let coord = CLLocationCoordinate2D(latitude: points[idx].lat, longitude: points[idx].lon)
            if points[idx].t - points[idx - 1].t > 300_000 {
                if cur.count >= 2 { lines.append(cur) }
                cur = [coord]
            } else {
                cur.append(coord)
            }
        }
        if cur.count >= 2 { lines.append(cur) }
        return lines
    }

    private static func computeRegion(points: [TrackPoint]) -> MKCoordinateRegion {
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
}

// MARK: - Kleur-helper op TrackSpeedGradient

extension TrackSpeedGradient {
    static func color(for fraction: Double) -> Color {
        let c = rgb(for: fraction)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    static func color(speedMs: Double, maxKmh: Double) -> Color {
        color(for: fraction(speedMs: speedMs, maxKmh: maxKmh))
    }

    static var gradientStops: [Color] {
        [
            color(for: 0.00),
            color(for: 0.22),
            color(for: 0.45),
            color(for: 0.68),
            color(for: 0.86),
            color(for: 1.00),
        ]
    }
}

// MARK: - Interactieve / inline Apple MapKit skidag-kaart

/// Rendert de skidag op een echte Apple MapKit-kaart met:
/// - **Pistes & liften**: echte pistekleuren + duidelijke gestippelde liften met lift-icoontjes,
/// - **Snelheid**: vloeiende gradatie van groen (langzaam) naar rood (topsnelheid),
/// - **Play / tijdlijn**: geanimeerde skiër-cursor en opbouwend actief spoor.
struct SkiDayRouteMapView: View {
    let points: [TrackPoint]
    let segments: [TrackSegment]
    let matches: [String: TrackSegmentMatch]
    let replay: SkiDayReplayState
    let interactive: Bool
    @Binding var cameraPosition: MapCameraPosition

    @Environment(\.colorScheme) private var colorScheme

    private var liftColor: Color {
        colorScheme == .dark || replay.isSatellite
            ? Color(hex: "#e2e8f0")
            : Color(hex: "#334155")
    }

    private var casingColor: Color {
        colorScheme == .dark || replay.isSatellite
            ? Color.black.opacity(0.72)
            : Color.white.opacity(0.92)
    }

    private func coordinates(from start: Int, to end: Int) -> [CLLocationCoordinate2D] {
        guard !points.isEmpty, start >= 0, end < points.count, start < end else { return [] }
        return (start...end).map {
            CLLocationCoordinate2D(latitude: points[$0].lat, longitude: points[$0].lon)
        }
    }

    private func clippedCoordinates(from start: Int, to end: Int, sample: ReplaySample) -> [CLLocationCoordinate2D] {
        guard !points.isEmpty, start <= sample.pointIndex else { return [] }
        let clampedEnd = min(end, sample.pointIndex)
        var coords: [CLLocationCoordinate2D] = []
        if start <= clampedEnd {
            coords.reserveCapacity((clampedEnd - start) + 2)
            for idx in start...clampedEnd {
                coords.append(CLLocationCoordinate2D(latitude: points[idx].lat, longitude: points[idx].lon))
            }
        }
        // Voeg het geïnterpoleerde punt toe als de playhead precies in dit segment zit.
        if sample.pointIndex >= start && sample.pointIndex < end && !sample.isPausedGap {
            coords.append(CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon))
        }
        return coords
    }

    private func runColor(for segment: TrackSegment) -> Color {
        Color(hex: TrackVisualization.pisteColorHex(for: segment, matches: matches, dark: colorScheme == .dark))
    }

    private func liftMidpoint(for segment: TrackSegment) -> CLLocationCoordinate2D? {
        guard segment.from >= 0, segment.to < points.count, segment.from <= segment.to else { return nil }
        let mid = (segment.from + segment.to) / 2
        return CLLocationCoordinate2D(latitude: points[mid].lat, longitude: points[mid].lon)
    }

    private func markerColor(for sample: ReplaySample) -> Color {
        if replay.colorMode == .speed {
            if sample.activeSegment?.kind == .lift {
                return liftColor
            }
            return TrackSpeedGradient.color(speedMs: sample.speedMs, maxKmh: replay.maxSpeedKmh)
        }
        if let seg = sample.activeSegment {
            return seg.kind == .lift ? liftColor : runColor(for: seg)
        }
        return Color.accentColor
    }

    private func markerSymbol(for sample: ReplaySample) -> String {
        if sample.isPausedGap { return "pause.fill" }
        if let seg = sample.activeSegment {
            if seg.kind == .lift {
                return LiftSymbol.systemName(for: matches[seg.id]?.liftType ?? "chair_lift")
            }
            return "figure.skiing.downhill"
        }
        return "figure.skiing.downhill"
    }

    var body: some View {
        let activeReplay = replay.isReplayActive
        let sample = activeReplay ? replay.currentSample : nil
        let baseOpacity = activeReplay ? 0.24 : 1.0

        Map(position: $cameraPosition, interactionModes: interactive ? .all : []) {
            // 1. Volledige route (bij actief afspelen gedimd op de achtergrond als context)
            if replay.colorMode == .piste {
                ForEach(Array(replay.sessionPolylines.enumerated()), id: \.offset) { _, coords in
                    MapPolyline(coordinates: coords)
                        .stroke(
                            casingColor.opacity(baseOpacity),
                            style: StrokeStyle(lineWidth: segments.isEmpty ? 7.0 : 4.2, lineCap: .round, lineJoin: .round)
                        )
                    MapPolyline(coordinates: coords)
                        .stroke(
                            (segments.isEmpty ? Color.accentColor : Color.secondary.opacity(0.55)).opacity(baseOpacity),
                            style: StrokeStyle(lineWidth: segments.isEmpty ? 4.2 : 2.2, lineCap: .round, lineJoin: .round)
                        )
                }

                // Liften eerst (duidelijk gestippeld met casing)
                ForEach(segments.filter { $0.kind == .lift }) { seg in
                    let coords = coordinates(from: seg.from, to: seg.to)
                    if coords.count >= 2 {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                casingColor.opacity(baseOpacity * 0.9),
                                style: StrokeStyle(lineWidth: 6.0, lineCap: .round, lineJoin: .round)
                            )
                        MapPolyline(coordinates: coords)
                            .stroke(
                                liftColor.opacity(baseOpacity),
                                style: StrokeStyle(lineWidth: 3.2, lineCap: .round, dash: [7, 5])
                            )
                    }
                }

                // Pistes in hun echte pistekleur bovenop
                ForEach(segments.filter { $0.kind == .run }) { seg in
                    let coords = coordinates(from: seg.from, to: seg.to)
                    if coords.count >= 2 {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                casingColor.opacity(baseOpacity),
                                style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round)
                            )
                        MapPolyline(coordinates: coords)
                            .stroke(
                                runColor(for: seg).opacity(baseOpacity),
                                style: StrokeStyle(lineWidth: 4.6, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
            } else {
                // Snelheidsmodus: liften subtiel gestippeld + snelheidsgradatie groen -> geel -> oranje -> rood
                ForEach(segments.filter { $0.kind == .lift }) { seg in
                    let coords = coordinates(from: seg.from, to: seg.to)
                    if coords.count >= 2 {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                casingColor.opacity(baseOpacity * 0.7),
                                style: StrokeStyle(lineWidth: 4.8, lineCap: .round, lineJoin: .round)
                            )
                        MapPolyline(coordinates: coords)
                            .stroke(
                                liftColor.opacity(baseOpacity * 0.75),
                                style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [6, 5])
                            )
                    }
                }

                ForEach(replay.speedBuckets) { bucket in
                    let coords = coordinates(from: bucket.startIndex, to: bucket.endIndex)
                    if coords.count >= 2 {
                        MapPolyline(coordinates: coords)
                            .stroke(
                                casingColor.opacity(baseOpacity),
                                style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round)
                            )
                        MapPolyline(coordinates: coords)
                            .stroke(
                                Color(hex: bucket.hexColor).opacity(baseOpacity),
                                style: StrokeStyle(lineWidth: 4.6, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
            }

            // 2. Geanimeerd afgelegd spoor tot aan de playhead tijdens Play / scrubben
            if let sample {
                if replay.colorMode == .piste {
                    if segments.isEmpty {
                        let coords = clippedCoordinates(from: 0, to: points.count - 1, sample: sample)
                        if coords.count >= 2 {
                            MapPolyline(coordinates: coords)
                                .stroke(casingColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
                            MapPolyline(coordinates: coords)
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4.6, lineCap: .round, lineJoin: .round))
                        }
                    } else {
                        ForEach(segments.filter { $0.kind == .lift && $0.from <= sample.pointIndex }) { seg in
                            let coords = clippedCoordinates(from: seg.from, to: seg.to, sample: sample)
                            if coords.count >= 2 {
                                MapPolyline(coordinates: coords)
                                    .stroke(casingColor, style: StrokeStyle(lineWidth: 6.0, lineCap: .round, lineJoin: .round))
                                MapPolyline(coordinates: coords)
                                    .stroke(liftColor, style: StrokeStyle(lineWidth: 3.2, lineCap: .round, dash: [7, 5]))
                            }
                        }
                        ForEach(segments.filter { $0.kind == .run && $0.from <= sample.pointIndex }) { seg in
                            let coords = clippedCoordinates(from: seg.from, to: seg.to, sample: sample)
                            if coords.count >= 2 {
                                MapPolyline(coordinates: coords)
                                    .stroke(casingColor, style: StrokeStyle(lineWidth: 7.8, lineCap: .round, lineJoin: .round))
                                MapPolyline(coordinates: coords)
                                    .stroke(runColor(for: seg), style: StrokeStyle(lineWidth: 4.8, lineCap: .round, lineJoin: .round))
                            }
                        }
                    }
                } else {
                    ForEach(segments.filter { $0.kind == .lift && $0.from <= sample.pointIndex }) { seg in
                        let coords = clippedCoordinates(from: seg.from, to: seg.to, sample: sample)
                        if coords.count >= 2 {
                            MapPolyline(coordinates: coords)
                                .stroke(liftColor.opacity(0.85), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: [6, 5]))
                        }
                    }
                    ForEach(replay.speedBuckets.filter { $0.startIndex <= sample.pointIndex }) { bucket in
                        let coords = clippedCoordinates(from: bucket.startIndex, to: bucket.endIndex, sample: sample)
                        if coords.count >= 2 {
                            MapPolyline(coordinates: coords)
                                .stroke(casingColor, style: StrokeStyle(lineWidth: 7.8, lineCap: .round, lineJoin: .round))
                            MapPolyline(coordinates: coords)
                                .stroke(Color(hex: bucket.hexColor), style: StrokeStyle(lineWidth: 4.8, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }

            // 3. Duidelijke lift-icoonbolletjes in pistes & liften-modus
            if replay.colorMode == .piste {
                ForEach(segments.filter { $0.kind == .lift }) { seg in
                    if let mid = liftMidpoint(for: seg) {
                        let visible = sample == nil || seg.from <= (sample?.pointIndex ?? 0)
                        let symbol = LiftSymbol.systemName(for: matches[seg.id]?.liftType ?? "chair_lift")
                        Annotation(matches[seg.id]?.name ?? "Lift", coordinate: mid) {
                            Image(systemName: symbol)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 19, height: 19)
                                .background(Color(hex: "#334155"), in: .circle)
                                .overlay {
                                    Circle().stroke(.white, lineWidth: 1.5)
                                }
                                .opacity(visible ? 1.0 : 0.35)
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }

            // 4. Start- (groen) en eindpunt (rood)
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

            // 5. Bewegende skiër-cursor tijdens afspelen / scrubben
            if let sample {
                let tint = markerColor(for: sample)
                Annotation("Positie", coordinate: CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon)) {
                    ZStack {
                        Circle()
                            .fill(tint.opacity(0.28))
                            .frame(width: 34, height: 34)
                        Circle()
                            .fill(tint)
                            .frame(width: 22, height: 22)
                            .overlay {
                                Circle().stroke(.white, lineWidth: 2.5)
                            }
                        Image(systemName: markerSymbol(for: sample))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(
            replay.isSatellite
                ? .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
                : .standard(elevation: .realistic, pointsOfInterest: .excludingAll)
        )
        .mapControlVisibility(interactive ? .automatic : .hidden)
    }
}

// MARK: - Legenda (pistekleuren & liften óf snelheidsschaal groen -> rood)

struct SkiDayColorLegend: View {
    let mode: TrackColorMode
    let maxSpeedKmh: Double

    var body: some View {
        if mode == .piste {
            HStack(spacing: 12) {
                legendDot(color: Color(hex: "#2563eb"), label: "Blauw")
                legendDot(color: Color(hex: "#dc2626"), label: "Rood")
                legendDot(color: Color(hex: "#18181b"), label: "Zwart", stroke: .secondary)
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1)
                        .stroke(Color.secondary, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .frame(width: 18, height: 2)
                    Text("Lift")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Legenda: blauw, rood en zwart voor pistes, gestippeld voor liften")
        } else {
            HStack(spacing: 8) {
                Text("0 km/u")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                LinearGradient(
                    colors: TrackSpeedGradient.gradientStops,
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 7)
                .clipShape(.capsule)
                Text("\(Int(maxSpeedKmh.rounded())) km/u")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Snelheidsschaal van 0 tot \(Int(maxSpeedKmh.rounded())) kilometer per uur, van groen naar rood")
        }
    }

    private func legendDot(color: Color, label: String, stroke: Color? = nil) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .overlay {
                    if let stroke {
                        Circle().stroke(stroke.opacity(0.6), lineWidth: 1)
                    }
                }
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Interactieve chronologische tijdlijn-scrubber

struct SkiDayTimelineScrubber: View {
    let timeline: ReplayTimelineModel
    let matches: [String: TrackSegmentMatch]
    let colorMode: TrackColorMode
    let maxSpeedKmh: Double
    let progress: Double
    let onScrub: (Double) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private func blockColor(for segment: TrackSegment) -> Color {
        if segment.kind == .lift {
            return colorScheme == .dark
                ? Color.white.opacity(0.30)
                : Color.secondary.opacity(0.35)
        }
        if colorMode == .speed {
            return TrackSpeedGradient.color(speedMs: segment.topSpeed, maxKmh: maxSpeedKmh)
        }
        return Color(hex: TrackVisualization.pisteColorHex(for: segment, matches: matches, dark: colorScheme == .dark))
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let thumbX = min(max(6, CGFloat(progress) * width), width - 6)

                ZStack(alignment: .leading) {
                    // Basisbalk
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 12)

                    // Gekleurde chronologische blokken voor elke afdaling & liftrit
                    ForEach(timeline.blocks) { block in
                        let startX = CGFloat(block.startFraction) * width
                        let segWidth = max(3, CGFloat(block.endFraction - block.startFraction) * width)
                        let played = block.startFraction <= progress + 0.001
                        RoundedRectangle(cornerRadius: 3)
                            .fill(blockColor(for: block.segment).opacity(played ? 1.0 : 0.45))
                            .frame(
                                width: segWidth,
                                height: block.segment.kind == .lift ? 7 : 12
                            )
                            .offset(x: startX)
                    }

                    // Vloeiende voortgangslijn bij dagen zonder afdaling/lift-blokken
                    if timeline.blocks.isEmpty {
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: max(6, CGFloat(progress) * width), height: 12)
                    }

                    // Versleepbare playhead-indicator
                    Capsule()
                        .fill(Color.primary)
                        .frame(width: 4, height: 24)
                        .overlay {
                            Capsule().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5)
                        }
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .position(x: thumbX, y: geo.size.height / 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = Double(value.location.x / width)
                            onScrub(min(1.0, max(0.0, fraction)))
                        }
                )
            }
            .frame(height: 28)

            // Begin-, huidige en eindtijd
            HStack {
                Text(timeline.points.first.map { SkiDayDateFormatter.time($0.t) } ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if let sample = timeline.sample(at: progress) {
                    Text(SkiDayDateFormatter.time(sample.timestampMs))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                }
                Spacer()
                Text(timeline.points.last.map { SkiDayDateFormatter.time($0.t) } ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chronologische tijdlijn")
        .accessibilityValue("\(Int((progress * 100).rounded())) procent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onScrub(min(1.0, progress + 0.05))
            case .decrement:
                onScrub(max(0.0, progress - 0.05))
            @unknown default:
                break
            }
        }
    }
}

// MARK: - Live telemetrie + afspeelbediening (Play/Pauze, vorig/volgend, snelheid)

struct SkiDayReplayDeck: View {
    @Bindable var replay: SkiDayReplayState
    let matches: [String: TrackSegmentMatch]
    var onExpandFullScreen: (() -> Void)?

    private var currentSample: ReplaySample? {
        replay.currentSample
    }

    private func activeSegmentTitle(sample: ReplaySample) -> (icon: String, text: String, tint: Color) {
        if sample.isPausedGap {
            return ("cup.and.saucer.fill", "Pauze", .secondary)
        }
        guard let seg = sample.activeSegment else {
            return ("point.topleft.down.to.point.bottomright.curvepath", "Verbinding", .secondary)
        }
        if let m = matches[seg.id] {
            if seg.kind == .lift {
                return (LiftSymbol.systemName(for: m.liftType ?? "chair_lift"), m.name, .secondary)
            }
            let title = m.ref.isEmpty ? m.name : "Piste \(m.ref) · \(m.name)"
            let tint = m.colorHex.map { Color(hex: $0) } ?? Color.accentColor
            return ("figure.skiing.downhill", title, tint)
        }
        if seg.kind == .lift {
            return ("cablecar.fill", "Liftrit", .secondary)
        }
        return ("figure.skiing.downhill", "Afdaling", Color.accentColor)
    }

    var body: some View {
        VStack(spacing: 10) {
            // Live telemetrie op het gekozen moment in de tijdlijn
            if let sample = currentSample {
                let info = activeSegmentTitle(sample: sample)
                let speedColor = TrackSpeedGradient.color(speedMs: sample.speedMs, maxKmh: replay.maxSpeedKmh)

                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Image(systemName: info.icon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(info.tint)
                        Text(info.text)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 10) {
                        Text(TrackAnalyzer.formatKmh(sample.speedMs))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(sample.activeSegment?.kind == .lift ? Color.secondary : speedColor)
                            .monospacedDigit()

                        if let alt = sample.alt {
                            Text("\(Int(alt.rounded())) m")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }

            // Interactieve chronologische tijdlijn-balk
            SkiDayTimelineScrubber(
                timeline: replay.timeline,
                matches: matches,
                colorMode: replay.colorMode,
                maxSpeedKmh: replay.maxSpeedKmh,
                progress: replay.progress
            ) { newProgress in
                replay.seek(to: newProgress, hapticOnSegmentChange: true)
            }

            // Afspeelknoppen
            HStack(spacing: 14) {
                // Afspeelsnelheid (10× / 30× / 60× / 180×)
                Button {
                    replay.cycleSpeed()
                } label: {
                    Text(replay.playbackSpeedLabel)
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Afspeelsnelheid \(replay.playbackSpeedLabel)")
                .accessibilityIdentifier("dayReplay.speedButton")

                Spacer(minLength: 4)

                Button {
                    replay.stepPreviousSegment()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vorige piste of lift")
                .accessibilityIdentifier("dayReplay.prevButton")

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    replay.togglePlay()
                } label: {
                    Image(systemName: replay.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.accentColor, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(replay.isPlaying ? "Pauzeer afspelen" : "Speel skidag af")
                .accessibilityIdentifier("dayReplay.playButton")

                Button {
                    replay.stepNextSegment()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Volgende piste of lift")
                .accessibilityIdentifier("dayReplay.nextButton")

                Spacer(minLength: 4)

                if let onExpandFullScreen {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onExpandFullScreen()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .background(Color.primary.opacity(0.08), in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open schermvullende interactieve kaart")
                    .accessibilityIdentifier("dayReplay.expandButton")
                } else {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        replay.reset()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(replay.progress > 0.001 ? .primary : .tertiary)
                            .frame(width: 34, height: 34)
                            .background(Color.primary.opacity(0.08), in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .disabled(replay.progress <= 0.001)
                    .accessibilityLabel("Terug naar begin")
                    .accessibilityIdentifier("dayReplay.resetButton")
                }
            }
        }
    }
}

// MARK: - Schermvullende interactieve skidag-kaart met 3D/Satelliet, snelheidsverloop & Play-tijdlijn

struct SkiDayFullScreenReplayView: View {
    let title: String
    let areaName: String?
    let points: [TrackPoint]
    let segments: [TrackSegment]
    let matches: [String: TrackSegmentMatch]
    @Bindable var replay: SkiDayReplayState
    let onOpenOnSkikaart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var lastCameraFollowAt: Date = .distantPast

    var body: some View {
        ZStack {
            SkiDayRouteMapView(
                points: points,
                segments: segments,
                matches: matches,
                replay: replay,
                interactive: true,
                cameraPosition: $cameraPosition
            )
            .ignoresSafeArea()

            // Bovenste zwevende Liquid Glass-bediening
            VStack(spacing: 0) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            replay.pause()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .frame(width: 38, height: 38)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Sluit interactieve kaart")
                        .accessibilityIdentifier("fullReplay.closeButton")

                        // Compacte kleurmodus-schakelaar (Pistes & liften | Snelheid)
                        HStack(spacing: 2) {
                            ForEach(TrackColorMode.allCases) { mode in
                                let active = replay.colorMode == mode
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    replay.colorMode = mode
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: mode.systemImage)
                                            .font(.caption.weight(.semibold))
                                        Text(mode.shortLabel)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(active ? .white : .primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.accentColor : Color.clear, in: .capsule)
                                    .contentShape(.capsule)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("fullReplay.mode.\(mode.rawValue)")
                            }
                        }
                        .padding(3)
                        .glassEffect(.regular.interactive(), in: .capsule)

                        Spacer(minLength: 4)

                        // Satelliet / reliëf-kaart schakelaar
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            replay.isSatellite.toggle()
                        } label: {
                            Image(systemName: replay.isSatellite ? "map.fill" : "globe.europe.africa.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(replay.isSatellite ? Color.accentColor : .primary)
                                .frame(width: 38, height: 38)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel(replay.isSatellite ? "Standaard reliëfkaart" : "Satellietkaart")
                        .accessibilityIdentifier("fullReplay.satelliteButton")

                        // Volg skiër / passend inzoomen
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            replay.followSkier.toggle()
                            if replay.followSkier, let sample = replay.currentSample {
                                focusOn(sample: sample, animated: true)
                            } else {
                                withAnimation(.easeInOut(duration: 0.35)) {
                                    cameraPosition = .region(replay.fitRegion)
                                }
                            }
                        } label: {
                            Image(systemName: replay.followSkier ? "location.fill" : "scope")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(replay.followSkier ? Color.accentColor : .primary)
                                .frame(width: 38, height: 38)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel(replay.followSkier ? "Volg skiër uitschakelen" : "Volg skiër tijdens afspelen")
                        .accessibilityIdentifier("fullReplay.followButton")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                Spacer()

                // Onderste zwevende Liquid Glass-tijdlijndock
                VStack(spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(areaName ?? title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            if areaName != nil {
                                Text(title)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Button {
                            replay.pause()
                            dismiss()
                            onOpenOnSkikaart()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "map")
                                    .font(.caption2.weight(.semibold))
                                Text("Pistekaart")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentColor.opacity(0.12), in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("fullReplay.openSkikaartButton")
                    }

                    SkiDayColorLegend(mode: replay.colorMode, maxSpeedKmh: replay.maxSpeedKmh)

                    SkiDayReplayDeck(
                        replay: replay,
                        matches: matches
                    )
                }
                .padding(14)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
        .onAppear {
            cameraPosition = .region(replay.fitRegion)
        }
        .onDisappear {
            replay.pause()
        }
        .onChange(of: replay.progress) { _, _ in
            guard replay.followSkier, replay.isPlaying, let sample = replay.currentSample else { return }
            let now = Date()
            guard now.timeIntervalSince(lastCameraFollowAt) >= 0.2 else { return }
            lastCameraFollowAt = now
            focusOn(sample: sample, animated: true)
        }
    }

    private func focusOn(sample: ReplaySample, animated: Bool) {
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.014)
        )
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) {
                cameraPosition = .region(region)
            }
        } else {
            cameraPosition = .region(region)
        }
    }
}

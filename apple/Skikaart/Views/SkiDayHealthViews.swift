import Charts
import SwiftUI

/// Hartslag en verbruik in het dagoverzicht, alleen gelezen uit Apple Gezondheid. Inhoud in een lijst, dus zonder glas.
struct SkiDayHealthSection: View {
    let stats: DayStats
    let matches: [String: TrackSegmentMatch]

    var body: some View {
        if AppleHealth.isAvailable, let start = stats.startT, let end = stats.endT, end > start {
            Section {
                SkiDayHealthRow(stats: stats, matches: matches,
                                start: Date(timeIntervalSince1970: start / 1000), end: Date(timeIntervalSince1970: end / 1000))
            } header: {
                Text("Hartslag en verbruik")
            } footer: {
                Text("Uit Apple Gezondheid. Skikaart bewaart en deelt deze cijfers niet.")
            }
        }
    }
}

private struct SkiDayHealthRow: View {
    let stats: DayStats
    let matches: [String: TrackSegmentMatch]
    let start: Date
    let end: Date

    private enum Phase: Equatable {
        case loading, connect, failed
        case loaded(HealthDay)
    }

    private struct Reload: Equatable {
        let start: Date
        /// Tijdens een opname schuift het einde steeds op. Eens per vijf minuten opnieuw lezen is genoeg.
        let end: Int
        let attempt: Int
    }

    @State private var phase = Phase.loading
    @State private var attempt = 0
    @State private var isConnecting = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            case .connect:
                Text("Zie je hartslag en verbruik bij je skidagen. Skikaart leest ze alleen en schrijft niets in Gezondheid.")
                    .font(.subheadline)
                Text("Vraagt je iPhone hoeveel je wilt delen? Kies dan alle gegevens, anders ontbreken oudere skidagen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button { connect() } label: {
                    // In een lijst krijgt het icoon van een Label de accentkleur en valt het weg op de knop.
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                        Text("Koppel Apple Gezondheid")
                    }
                    .frame(maxWidth: .infinity)
                }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isConnecting)
                    .accessibilityIdentifier("dayDetail.health.connect")
            case .failed:
                Text("Apple Gezondheid is nu niet te lezen.").font(.subheadline)
                Button("Probeer opnieuw") { attempt += 1 }.buttonStyle(.bordered)
            case .loaded(let day) where day.isEmpty:
                SkiDayHealthEmpty()
            case .loaded(let day):
                SkiDayHealthContent(day: day, segments: stats.timelineSegments, runs: stats.runs, matches: matches)
            }
        }
        .padding(.vertical, 6)
        .task(id: Reload(start: start, end: Int(end.timeIntervalSince1970 / 300), attempt: attempt)) { await load() }
        // Toegang kan intussen in de Gezondheid-app zijn gewijzigd.
        .onChange(of: scenePhase) { _, now in
            if now == .active, !isConnecting { attempt += 1 }
        }
    }

    private func load() async {
        do {
            if try await AppleHealth.needsPermission() {
                phase = .connect
                return
            }
            let day = try await AppleHealth.load(from: start, to: end)
            guard !Task.isCancelled else { return }
            phase = .loaded(day)
        } catch {
            guard !Task.isCancelled else { return }
            // Houd cijfers die er al staan, bijvoorbeeld als Gezondheid door de vergrendeling even dicht is.
            if case .loaded = phase { return }
            phase = .failed
        }
    }

    private func connect() {
        isConnecting = true
        Task {
            do {
                try await AppleHealth.requestPermission()
                #if DEBUG
                try await AppleHealth.addDemoData(from: start, to: end)
                #endif
                await load()
            } catch {
                phase = .failed
            }
            isConnecting = false
        }
    }
}

struct SkiDayHealthEmpty: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Geen metingen gevonden").font(.subheadline.weight(.semibold))
            Text("Draag je Apple Watch tijdens het skiën. Had je hem wel om? Open de Gezondheid-app, tik op je profiel en kijk bij Apps of Skikaart mag lezen. Voor oudere skidagen is toegang tot alle gegevens nodig.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dayDetail.health.empty")
    }
}

struct SkiDayHealthContent: View {
    let day: HealthDay
    let segments: [TrackSegment]
    let runs: [TrackSegment]
    let matches: [String: TrackSegmentMatch]

    var body: some View {
        let heart = HealthInsights.summary(day.heart, segments: segments)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                MetricColumn(label: "Gem. hartslag", value: heart.map { "\($0.average)" } ?? "–")
                Divider()
                MetricColumn(label: "Hoogste", value: heart.map { "\($0.highest)" } ?? "–")
                Divider()
                MetricColumn(label: "Verbruik",
                             value: day.kilocalories.map { "\(DutchDistance.number($0, decimals: 0)) kcal" } ?? "–")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dayDetail.health.figures")
            if let heart {
                HeartRateChart(points: HealthInsights.chart(day.heart))
                VStack(spacing: 8) {
                    if let ski = heart.ski { row("Tijdens het skiën", "gem. \(ski)") }
                    if let lift = heart.lift { row("In de lift", "gem. \(lift)") }
                    row("Hoogste hartslag", "\(heart.highest) om \(SkiDayDateFormatter.time(heart.highestT))")
                    if let hardest = heart.hardest {
                        row("Zwaarste: \(name(hardest.segment))", "gem. \(hardest.bpm)")
                    }
                }
                if heart.isSparse {
                    Text("Er zijn weinig metingen. Start tijdens het skiën ook een training op je Watch, dan meet hij om de paar seconden.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func name(_ run: TrackSegment) -> String {
        if let match = matches[run.id] { return match.name == match.ref ? "Piste \(match.ref)" : match.name }
        return "Afdaling \((runs.firstIndex(of: run) ?? 0) + 1)"
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).monospacedDigit().fixedSize()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

struct HeartRateChart: View {
    let points: [HeartChartPoint]
    @State private var selected: Date?

    private var current: HeartChartPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    private var domain: ClosedRange<Double> {
        let low = ((points.map(\.bpm).min() ?? 60) / 20).rounded(.down) * 20
        let high = ((points.map(\.bpm).max() ?? 160) / 20).rounded(.up) * 20
        return low...max(low + 40, high)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let current {
                    Text("\(SkiDayDateFormatter.time(current.t)) · \(Int(current.bpm.rounded())) slagen per minuut")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(.red)
                } else {
                    Text("Slagen per minuut · schuif over de grafiek").foregroundStyle(.secondary)
                }
            }
            .font(.caption)

            Chart {
                ForEach(points) { point in
                    if point.isAlone {
                        PointMark(x: .value("Tijd", point.date), y: .value("Hartslag", point.bpm))
                            .foregroundStyle(.red)
                            .symbolSize(24)
                    } else {
                        LineMark(x: .value("Tijd", point.date), y: .value("Hartslag", point.bpm),
                                 series: .value("Deel", point.piece))
                            .foregroundStyle(.red)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                }
                if let current {
                    RuleMark(x: .value("Gekozen", current.date))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    PointMark(x: .value("Gekozen", current.date), y: .value("Hartslag", current.bpm))
                        .foregroundStyle(.red)
                        .symbolSize(64)
                }
            }
            .chartYScale(domain: domain)
            .chartXSelection(value: $selected)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(SkiDayDateFormatter.time(date.timeIntervalSince1970 * 1000)).font(.caption2)
                        }
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 140)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
            .accessibilityIdentifier("dayDetail.health.chart")
        }
    }

    private var summary: String {
        let low = Int((points.map(\.bpm).min() ?? 0).rounded())
        let high = Int((points.map(\.bpm).max() ?? 0).rounded())
        return "Grafiek van je hartslag, van \(low) tot \(high) slagen per minuut"
    }
}

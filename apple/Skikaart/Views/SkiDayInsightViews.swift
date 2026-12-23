import Charts
import SwiftUI

/// Extra statistieken in het dagoverzicht. Allemaal inhoud in een lijst, dus zonder glas.

// MARK: - Records

struct SkiRecordRow: View {
    let record: SkiRecord
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: record.kind.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.kind.title)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(record.text)
                .font(.headline)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct SkiDayRecordsSection: View {
    let records: [SkiRecord]

    var body: some View {
        if !records.isEmpty {
            Section("Persoonlijk record") {
                ForEach(records) { SkiRecordRow(record: $0, detail: $0.kind == .bestDay ? "Je beste dag tot nu toe" : "Je beste tot nu toe") }
            }
        }
    }
}

// MARK: - Hoogtegrafiek

struct SkiDayElevationSection: View {
    let stats: DayStats

    var body: some View {
        if stats.maxAlt != nil {
            Section("Hoogte over de dag") { SkiDayElevationRow(stats: stats) }
        }
    }
}

/// Berekent de lijn buiten de hoofdthread en alleen als er punten bij komen.
private struct SkiDayElevationRow: View {
    let stats: DayStats
    @State private var samples: [ElevationSample]?

    var body: some View {
        Group {
            if let samples {
                SkiDayElevationChart(samples: samples)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 168)
            }
        }
        .task(id: stats.points.count) {
            let points = stats.points
            let segments = stats.timelineSegments
            samples = await Task.detached(priority: .userInitiated) {
                SkiDayInsights.elevation(points: points, segments: segments)
            }.value
        }
    }
}

struct SkiDayElevationChart: View {
    let samples: [ElevationSample]
    @State private var selected: Date?

    private static let liftColor = Color.orange

    private var domain: ClosedRange<Double> {
        let low = samples.map(\.altitude).min() ?? 0
        let high = samples.map(\.altitude).max() ?? 100
        let step = high - low > 400 ? 200.0 : 50.0
        let bottom = (low / step).rounded(.down) * step
        return bottom...max(bottom + step, (high / step).rounded(.up) * step)
    }

    private var current: ElevationSample? {
        guard let selected else { return nil }
        return samples.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let current {
                    Text("\(SkiDayDateFormatter.time(current.t)) · \(PisteFormat.altitude(current.altitude))")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("Schuif over de grafiek")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)

            Chart {
                ForEach(samples) { sample in
                    LineMark(
                        x: .value("Tijd", sample.date),
                        y: .value("Hoogte", sample.altitude),
                        series: .value("Deel", sample.piece)
                    )
                    .foregroundStyle(color(sample.kind))
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                if let current {
                    RuleMark(x: .value("Gekozen", current.date))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    PointMark(x: .value("Gekozen", current.date), y: .value("Hoogte", current.altitude))
                        .foregroundStyle(Color.accentColor)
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
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let altitude = value.as(Double.self) {
                            Text(PisteFormat.altitude(altitude)).font(.caption2).monospacedDigit()
                        }
                    }
                }
            }
            .frame(height: 168)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
            .accessibilityIdentifier("dayDetail.elevationChart")

            HStack(spacing: 14) {
                legend("Skiën", color(.run))
                legend("Lift", color(.lift))
                legend("Overig", color(nil))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
    }

    private var summary: String {
        let low = PisteFormat.altitude(samples.map(\.altitude).min() ?? 0)
        let high = PisteFormat.altitude(samples.map(\.altitude).max() ?? 0)
        return "Hoogtegrafiek van de dag, van \(low) tot \(high)"
    }

    private func color(_ kind: TrackSegmentKind?) -> Color {
        switch kind {
        case .run: .accentColor
        case .lift: Self.liftColor
        case nil: .gray
        }
    }

    private func legend(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 14, height: 4)
            Text(label)
        }
    }
}

// MARK: - Verdeling

struct ShareItem: Identifiable {
    var id: String { label }
    let label: String
    let detail: String
    let value: Double
    let color: Color
    /// Een zwarte piste valt in donkere modus anders weg.
    var outlined = false
}

/// Balk met de verdeling en daaronder per deel de naam, het aantal en het percentage.
struct ShareBreakdown: View {
    let items: [ShareItem]

    var body: some View {
        let total = max(items.map(\.value).reduce(0, +), 1)
        let percentages = SkiDayInsights.percentages(items.map(\.value))
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geometry in
                let width = max(0, geometry.size.width - CGFloat(max(0, items.count - 1)) * 2)
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        block(item, radius: 3).frame(width: width * item.value / total)
                    }
                }
            }
            .frame(height: 14)
            .accessibilityHidden(true)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 8) {
                    block(item, radius: 3).frame(width: 12, height: 12)
                    Text(item.label).font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                    Text("\(percentages[index])%")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, alignment: .trailing)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    private func block(_ item: ShareItem, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(item.color)
            .overlay {
                if item.outlined { RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.5)) }
            }
    }
}

struct SkiDayTimeSection: View {
    let split: SkiTimeSplit?

    var body: some View {
        if let split {
            Section {
                ShareBreakdown(items: [
                    item("Skiën", split.ski, .accentColor),
                    item("In de lift", split.lift, .orange),
                    item("Rust en overig", split.rest, .gray),
                ])
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("dayDetail.timeSplit")
            } header: {
                Text("Je tijd")
            } footer: {
                Text("Rust en overig is wachten, pauze en stukken die niet als afdaling of lift zijn herkend.")
            }
        }
    }

    private func item(_ label: String, _ seconds: Double, _ color: Color) -> ShareItem {
        ShareItem(label: label, detail: TrackAnalyzer.formatDuration(seconds), value: seconds, color: color)
    }
}

struct SkiDayColorsSection: View {
    let shares: [PisteColorShare]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Zonder herkende piste zegt deze verdeling niets.
        if shares.contains(where: { $0.colorHex != nil }) {
            Section("Pistekleuren") {
                ShareBreakdown(items: shares.map { share in
                    ShareItem(
                        label: share.label,
                        detail: "\(share.runs)× · \(TrackAnalyzer.formatDistance(share.meters))",
                        value: share.meters,
                        color: share.colorHex.map { Color(hex: $0) } ?? .gray,
                        outlined: colorScheme == .dark && PisteBadge.isBlackPiste(share.colorHex ?? "")
                    )
                })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("dayDetail.colorShares")
            }
        }
    }
}

// MARK: - Beste afdalingen

struct BestRunRow: View {
    let run: BestRun
    let name: String?

    private var title: String {
        switch run.kind {
        case .longest: "Langste"
        case .mostVertical: "Meeste hoogtemeters"
        case .fastest: "Snelste"
        }
    }

    private var value: String {
        switch run.kind {
        case .longest: TrackAnalyzer.formatDistance(run.segment.meters)
        case .mostVertical: PisteFormat.altitude(run.segment.vertical)
        case .fastest: TrackAnalyzer.formatKmh(run.segment.topSpeed)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text("\(SkiDayDateFormatter.time(run.segment.startT)) · \(name ?? "Afdaling")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(value).font(.headline).monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}

// MARK: - Vergelijking en gebied

struct SkiDayComparisonSection: View {
    let comparison: SeasonComparison?
    let recording: Bool

    var body: some View {
        if let comparison {
            Section {
                ForEach(comparison.rows) { row in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.label).font(.body.weight(.medium))
                            Text("Gemiddeld \(row.average)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Text(row.value).font(.headline)
                        Text(change(row.change))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 58, alignment: .trailing)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Vergeleken met je seizoen")
            } footer: {
                Text("Het gemiddelde van je \(comparison.otherDays) andere skidagen in \(comparison.season)."
                    + (recording ? " Deze skidag loopt nog." : ""))
            }
        }
    }

    private func change(_ percent: Int) -> String {
        percent == 0 ? "gelijk" : percent > 0 ? "+\(percent)%" : "−\(-percent)%"
    }
}

struct SkiDayAreaSection: View {
    let areaName: String?
    let skied: Int
    let total: Int

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(skied) van de \(total) pistes geskied").font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Text("\(Int((Double(skied) / Double(max(total, 1)) * 100).rounded()))%")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
                ProgressView(value: Double(skied), total: Double(max(total, 1))).tint(SkikaartColor.ok)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dayDetail.areaProgress")
        } header: {
            Text(areaName.map { "Verkend in \($0)" } ?? "Gebied verkend")
        } footer: {
            Text("Telt al je skidagen in dit gebied, plus de pistes die je zelf hebt afgevinkt.")
        }
    }
}

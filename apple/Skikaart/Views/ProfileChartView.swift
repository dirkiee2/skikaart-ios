import Charts
import SwiftUI
import UIKit

/// Native Swift Charts hoogteprofiel met steilheidsvulling en interactief schuiven (cursor op de kaart volgt mee).
struct ProfileChartView: View {
    let series: ProfileSeries
    let steepSegments: [SteepRunSegment]
    let onScrub: ([Double]?) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedDistance: Double?
    @State private var lastSteepClass: Int?

    private struct LinePoint: Identifiable {
        let id: Int
        let chain: Int
        let distance: Double
        let height: Double
    }

    private struct BandPoint: Identifiable {
        let id: String
        let bandKey: String
        let steepClass: Int
        let distance: Double
        let height: Double
    }

    private var totalDistance: Double {
        max(1.0, series.distances.last ?? 1.0)
    }

    private var yDomain: ClosedRange<Double> {
        let minH = series.heights.min() ?? 0
        let maxH = series.heights.max() ?? 100
        let span = max(maxH - minH, 50)
        let step = Self.niceStep(span)
        let lo = floor(minH / step) * step
        let hi = ceil(maxH / step) * step
        return lo...max(lo + step, hi)
    }

    private var linePoints: [LinePoint] {
        let breakSet = Set(series.breaks)
        var chain = 0
        var out: [LinePoint] = []
        out.reserveCapacity(series.heights.count)
        for i in 0..<min(series.distances.count, series.heights.count) {
            if i > 0 && breakSet.contains(i) {
                chain += 1
            }
            out.append(LinePoint(id: i, chain: chain, distance: series.distances[i], height: series.heights[i]))
        }
        return out
    }

    private var bandPoints: [BandPoint] {
        var out: [BandPoint] = []
        for (idx, seg) in steepSegments.enumerated() {
            let start = max(0, seg.i)
            let end = min(series.distances.count - 1, min(series.heights.count - 1, seg.j))
            guard end > start else { continue }
            let key = "\(idx)-\(seg.c)"
            for k in start...end {
                out.append(BandPoint(
                    id: "\(key)-\(k)",
                    bandKey: key,
                    steepClass: seg.c,
                    distance: series.distances[k],
                    height: series.heights[k]
                ))
            }
        }
        return out
    }

    private var selectedIndex: Int? {
        guard let dist = selectedDistance, !series.distances.isEmpty else { return nil }
        if let found = series.distances.firstIndex(where: { $0 >= dist }) {
            return found
        }
        return series.distances.count - 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Hoogteprofiel")
                    .accessibilityIdentifier("run.profileTitle")
                    .font(.headline)
                Spacer()
                if let idx = selectedIndex {
                    Text(readout(at: idx))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("Schuif over de grafiek")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Chart {
                ForEach(bandPoints) { pt in
                    AreaMark(
                        x: .value("Afstand", pt.distance),
                        yStart: .value("Basis", yDomain.lowerBound),
                        yEnd: .value("Hoogte", pt.height),
                        series: .value("Band", pt.bandKey)
                    )
                    .foregroundStyle(steepColor(for: pt.steepClass))
                }

                ForEach(linePoints) { pt in
                    LineMark(
                        x: .value("Afstand", pt.distance),
                        y: .value("Hoogte", pt.height),
                        series: .value("Deel", pt.chain)
                    )
                    .foregroundStyle(.primary)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                }

                if let idx = selectedIndex, idx < series.distances.count, idx < series.heights.count {
                    RuleMark(x: .value("Cursor", series.distances[idx]))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))

                    PointMark(
                        x: .value("Cursor", series.distances[idx]),
                        y: .value("Hoogte", series.heights[idx])
                    )
                    .foregroundStyle(Color.accentColor)
                    .symbolSize(64)
                }
            }
            .chartYScale(domain: yDomain)
            .chartXScale(domain: 0...totalDistance)
            .chartXSelection(value: $selectedDistance)
            .chartXAxis {
                AxisMarks(values: [0, totalDistance]) { value in
                    AxisValueLabel {
                        if let d = value.as(Double.self) {
                            Text(d <= 1 ? "Top" : formatDist(d))
                                .font(.caption2)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let h = value.as(Double.self) {
                            Text("\(Int(h.rounded())) m")
                                .font(.caption2)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .frame(height: 168)
            .onChange(of: selectedIndex) { _, newIdx in
                guard let idx = newIdx, idx < series.points.count else {
                    lastSteepClass = nil
                    onScrub(nil)
                    return
                }
                if idx < series.gradients.count {
                    let cls = Self.steepClass(series.gradients[idx])
                    if let prev = lastSteepClass, prev != cls {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                    lastSteepClass = cls
                }
                onScrub(series.points[idx])
            }
            .accessibilityLabel("Hoogteprofiel van de piste")

            HStack(spacing: 12) {
                legendChip(label: "tot 15%", cls: 0)
                legendChip(label: "15–30%", cls: 1)
                legendChip(label: "30–45%", cls: 2)
                legendChip(label: "45%+", cls: 3)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func legendChip(label: String, cls: Int) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(steepColor(for: cls))
                .frame(width: 11, height: 11)
            Text(label)
        }
    }

    private func steepColor(for cls: Int) -> Color {
        if colorScheme == .dark {
            switch cls {
            case 0: return Color(hex: "#263447")
            case 1: return Color(hex: "#385273")
            case 2: return Color(hex: "#4f74a3")
            default: return Color(hex: "#6e9bd1")
            }
        }
        switch cls {
        case 0: return Color(hex: "#dfe7f0")
        case 1: return Color(hex: "#a7bbd3")
        case 2: return Color(hex: "#6a88ad")
        default: return Color(hex: "#2c4a70")
        }
    }

    private func readout(at idx: Int) -> String {
        let d = idx < series.distances.count ? formatDist(series.distances[idx]) : ""
        let h = idx < series.heights.count ? "\(Int(series.heights[idx].rounded())) m" : ""
        let g = idx < series.gradients.count ? "\(Int(series.gradients[idx].rounded()))%" : ""
        return "\(d) · \(h) · \(g)"
    }

    private func formatDist(_ m: Double) -> String {
        if m >= 1000 {
            return String(format: "%.1f km", m / 1000.0)
        }
        return "\(Int(m.rounded())) m"
    }

    private static func steepClass(_ gradient: Double) -> Int {
        if gradient < 15 { return 0 }
        if gradient < 30 { return 1 }
        if gradient < 45 { return 2 }
        return 3
    }

    private static func niceStep(_ range: Double) -> Double {
        for s in [25.0, 50.0, 100.0, 200.0, 250.0, 500.0] where range / s <= 4 {
            return s
        }
        return 1000
    }
}

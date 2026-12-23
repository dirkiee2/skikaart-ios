import SwiftUI
import UIKit

/// Piste-detailscherm: bordje, hoogteprofiel (Swift Charts), statistieken, routeactie en native ShareLink.
struct RunDetailView: View {
    @Bindable var model: AppModel
    let run: RunSummary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var stats: ProfileStats?
    @State private var steepSegments: [SteepRunSegment] = []
    @State private var featureCount = 1
    @State private var startEndpoint: RouteEndpoint?
    @State private var shareText: String?
    @State private var loadFailed = false
    @State private var isLoadingStats = true

    private var subtitleText: String {
        if let stats, let startHeight = RunFillGeometry.startAltitude(series: stats.series, isArea: run.props.isArea) {
            return PisteFormat.startLine(difficulty: run.difficultyLabel, startAltitude: startHeight)
        }
        return [run.kindLabel, model.activeArea?.n].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var metricTileViews: some View {
        RunMetricTile(value: PisteFormat.length(run.length), label: "lengte")
        RunMetricTile(
            value: stats.map { "\(PisteFormat.altitude($0.vertical)) ↓" } ?? (loadFailed ? "–" : "…"),
            label: "hoogteverschil"
        )
        RunMetricTile(
            value: stats.map { "\(Int($0.maxGradient.rounded()))%" } ?? (loadFailed ? "–" : "…"),
            label: "steilste stuk"
        )
    }

    @ViewBuilder private var metricTiles: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { metricTileViews }
        } else {
            HStack(alignment: .top, spacing: 8) { metricTileViews }
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    PisteBadge(
                        label: run.props.ref.isEmpty ? run.props.label : run.props.ref,
                        colorHex: run.colorHex,
                        shape: run.shape,
                        accessibilityText: run.difficultyLabel
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(run.displayTitle)
                            .font(.headline)
                        Text(subtitleText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                HStack(spacing: 10) {
                    Button {
                        if let ep = startEndpoint {
                            model.openRoute(to: ep)
                        } else if run.midpoint.count >= 2 {
                            model.openRoute(to: RouteEndpoint(label: run.displayTitle, lon: run.midpoint[0], lat: run.midpoint[1]))
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.turn.up.right")
                            Text("Route naar begin")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.regular)
                    .accessibilityIdentifier("run.routeButton")

                    if let shareText {
                        ShareLink(item: shareText) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Deel")
                            }
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .controlSize(.regular)
                    }
                }
                .padding(.vertical, 4)

                skiedRunToggleRow

                metricTiles
                    .padding(.vertical, 4)
            }

            Section {
                if let stats, stats.series.points.count > 1 {
                    ProfileChartView(
                        series: stats.series,
                        steepSegments: steepSegments,
                        onScrub: { pt in
                            if let pt, pt.count >= 2 {
                                model.setProfileCursor(lon: pt[0], lat: pt[1])
                            } else {
                                model.clearProfileCursor()
                            }
                        }
                    )
                } else if isLoadingStats {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Hoogteprofiel berekenen…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    Text("Hoogtegegevens konden niet worden geladen.")
                        .foregroundStyle(.secondary)
                    Button("Opnieuw proberen") { Task { await loadRunData() } }
                        .accessibilityIdentifier("run.retryProfileButton")
                }
            }

            Section {
                HStack(spacing: 10) {
                    Button {
                        model.openRun3D(run: run, fly: false)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "cube")
                            Text("Bekijk in 3D")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .controlSize(.regular)
                    .accessibilityIdentifier("run.view3dButton")

                    Button {
                        model.openRun3D(run: run, fly: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "airplane")
                            Text("Vlieg eroverheen")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .controlSize(.regular)
                    .accessibilityIdentifier("run.flyButton")
                }
                .padding(.vertical, 2)

                if run.props.groomed == "backcountry" || run.props.lit || featureCount > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if run.props.groomed == "backcountry" {
                                Label("Niet geprepareerd", systemImage: "exclamationmark.triangle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SkikaartColor.warn)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(SkikaartColor.warnBg, in: .capsule)
                            }
                            if run.props.lit {
                                Label("Verlicht", systemImage: "lightbulb.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.secondary.opacity(0.14), in: .capsule)
                            }
                            if featureCount > 1 {
                                Text("\(featureCount) delen")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.secondary.opacity(0.14), in: .capsule)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            if let ep = startEndpoint {
                PlaceActionsSection(model: model, name: run.displayTitle, kind: "run", lon: ep.lon, lat: ep.lat)
            } else if run.midpoint.count >= 2 {
                PlaceActionsSection(model: model, name: run.displayTitle, kind: "run", lon: run.midpoint[0], lat: run.midpoint[1])
            }

            if let stats {
                Section("Hoogte en helling") {
                    LabeledContent("Top", value: PisteFormat.altitude(stats.top))
                    LabeledContent("Dal", value: PisteFormat.altitude(stats.bottom))
                    LabeledContent("Gemiddelde helling", value: "\(Int(stats.avgGradient.rounded()))%")
                    LabeledContent("Steiler dan 30%", value: "\(Int(stats.steepShare.rounded()))%")
                }
                .monospacedDigit()
            }

            Section {
                Text("Hoogtes en hellingen zijn berekend uit een hoogtemodel en kunnen afwijken van de borden in het gebied.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle(run.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: run.key) {
            await loadRunData()
        }
        .onDisappear {
            model.clearProfileCursor()
        }
    }

    private func loadRunData() async {
        guard let core = model.core else { return }
        isLoadingStats = true
        loadFailed = false

        if let meta = try? await core.runMeta(key: run.key) {
            featureCount = meta.featureCount
            if let bbox = meta.bounds, bbox.count == 4 {
                model.fitBounds(bbox, animated: true)
            }
        }

        let loaded = await model.loadRunProfile(run)
        let elev = model.dem.syncElevationProvider()
        if let loadedStats = loaded {
            stats = loadedStats
            steepSegments = (try? await core.steepRunsForSeries(loadedStats.series)) ?? []
        } else {
            loadFailed = true
        }
        isLoadingStats = false

        guard !Task.isCancelled else { return }
        if loaded == nil {
            model.clearRunFill()
        } else if model.runFill.currentKey != run.key {
            await model.playRunFill(for: run, animated: !reduceMotion)
        }

        if let ep = try? await core.runStartEndpoint(runKey: run.key, elevation: elev) {
            startEndpoint = ep
            let payload = SharedPayload(
                kind: "plek",
                lon: ep.lon,
                lat: ep.lat,
                name: run.displayTitle,
                area: model.activeArea?.id
            )
            if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
                let areaName = model.activeArea?.n ?? "Skikaart"
                shareText = "\(run.displayTitle) (\(areaName)): \(url)"
            }
        }
    }

    @ViewBuilder
    private var skiedRunToggleRow: some View {
        let rec = model.skiedRunRecord(run.key)
        let isSkied = rec != nil
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.snappy) {
                model.toggleRunSkied(run.key)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isSkied ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSkied ? SkikaartColor.ok : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(isSkied ? "Geskied" : "Markeer als geskied")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let rec {
                        let countNote = rec.count > 1 ? "\(rec.count) keer · " : ""
                        let srcNote = rec.autoDetected ? "herkend in Mijn skidag" : "handmatig afgevinkt"
                        Text("\(countNote)\(srcNote)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(isSkied ? "Wis" : "Afvinken")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSkied ? Color.secondary : SkikaartColor.ok)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSkied ? "Geskied, tik om vinkje te wissen" : "Markeer deze piste als geskied")
        .accessibilityIdentifier("run.skiedToggleButton")
    }
}

struct MetricColumn: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tegel met waarde en bijschrift in de pistekop (ondoorzichtige lijstrij, geen glas).
private struct RunMetricTile: View {
    let value: String
    let label: String

    private var spokenValue: String {
        switch value {
        case "…": return "wordt geladen"
        case "–": return "niet beschikbaar"
        default: return value
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3.bold())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(spokenValue)")
    }
}

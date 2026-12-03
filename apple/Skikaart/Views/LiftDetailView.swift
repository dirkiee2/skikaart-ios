import SwiftUI

/// Lift-detailscherm: lifttype, ritduur, hoogtewinst, kenmerken, route naar dalstation en ShareLink.
struct LiftDetailView: View {
    @Bindable var model: AppModel
    let lift: LiftSummary

    @State private var stats: ProfileStats?
    @State private var bottomEndpoint: RouteEndpoint?
    @State private var shareText: String?
    @State private var isLoadingStats = true

    private var titleText: String {
        if !lift.props.label.isEmpty { return lift.props.label }
        if !lift.props.name.isEmpty { return lift.props.name }
        return lift.typeLabel
    }

    private var extras: [String] {
        var out: [String] = []
        if lift.props.detachable { out.append("Ontkoppelbaar") }
        if lift.props.bubble { out.append("Met kap") }
        if lift.props.heating { out.append("Verwarmde stoelen") }
        return out
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: LiftSymbol.systemName(for: lift.props.liftType))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 36, height: 36)
                        .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(titleText)
                            .font(.headline)
                        Text([lift.typeLabel, model.activeArea?.n].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                HStack(spacing: 10) {
                    Button {
                        if let ep = bottomEndpoint {
                            model.openRoute(to: ep)
                        } else if lift.midpoint.count >= 2 {
                            model.openRoute(to: RouteEndpoint(label: "Dalstation \(titleText)", lon: lift.midpoint[0], lat: lift.midpoint[1]))
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.turn.up.right")
                            Text("Route naar dalstation")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.regular)

                    if let shareText {
                        ShareLink(item: shareText) {
                            Label("Deel", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .controlSize(.regular)
                    }
                }
                .padding(.vertical, 4)
            }

            if let ep = bottomEndpoint {
                PlaceActionsSection(model: model, name: "Dalstation \(titleText)", kind: "lift", lon: ep.lon, lat: ep.lat)
            } else if lift.midpoint.count >= 2 {
                PlaceActionsSection(model: model, name: "Dalstation \(titleText)", kind: "lift", lon: lift.midpoint[0], lat: lift.midpoint[1])
            }

            Section {
                HStack {
                    if let dur = lift.props.duration, dur > 0 {
                        MetricColumn(label: "Ritduur", value: "\(max(1, Int((dur / 60.0).rounded()))) min")
                    } else {
                        MetricColumn(label: "Lengte", value: stats.map { formatDist($0.length) } ?? (isLoadingStats ? "…" : "–"))
                    }
                    Divider()
                    MetricColumn(
                        label: "Omhoog",
                        value: stats.map { "\(Int(abs($0.end - $0.start).rounded())) m ↑" } ?? (isLoadingStats ? "…" : "–")
                    )
                    Divider()
                    MetricColumn(
                        label: "Bergstation",
                        value: stats.map { "\(Int(max($0.start, $0.end).rounded())) m" } ?? (isLoadingStats ? "…" : "–")
                    )
                }
                .padding(.vertical, 4)

                if !extras.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(extras, id: \.self) { tag in
                                Text(tag)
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

            Section("Gegevens") {
                if let stats {
                    LabeledContent("Lengte", value: formatDist(stats.length))
                    LabeledContent("Dalstation", value: "\(Int(min(stats.start, stats.end).rounded())) m")
                    LabeledContent("Bergstation", value: "\(Int(max(stats.start, stats.end).rounded())) m")
                }
                if let occ = lift.props.occupancy, occ > 0 {
                    LabeledContent("Personen", value: "\(occ) per stoel/cabine")
                }
                if let cap = lift.props.capacity, cap > 0 {
                    LabeledContent("Capaciteit", value: "\(cap) p/uur")
                }
            }
            .monospacedDigit()

            Section {
                Text("Gegevens uit OpenStreetMap; hoogtes berekend uit een hoogtemodel.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle(titleText)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: lift.id) {
            await loadLiftData()
        }
    }

    private func loadLiftData() async {
        guard let core = model.core else { return }
        isLoadingStats = true
        if let bbox = try? await core.liftBounds(id: lift.id), bbox.count == 4 {
            model.fitBounds(bbox, animated: true)
            _ = await model.dem.preloadTiles(for: bbox, maxConcurrent: 4)
        } else if let area = model.activeArea {
            _ = await model.dem.preloadTiles(for: area.b, maxConcurrent: 4)
        }
        let elev = model.dem.syncElevationProvider()
        stats = try? await core.profileStatsForLift(liftId: lift.id, elevation: elev)
        isLoadingStats = false

        if let ep = try? await core.liftBottomEndpoint(liftId: lift.id, elevation: elev) {
            bottomEndpoint = ep
            let payload = SharedPayload(
                kind: "plek",
                lon: ep.lon,
                lat: ep.lat,
                name: "Dalstation \(titleText)",
                area: model.activeArea?.id
            )
            if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
                let areaName = model.activeArea?.n ?? "Skikaart"
                shareText = "Dalstation \(titleText) (\(areaName)): \(url)"
            }
        }
    }

    private func formatDist(_ m: Double) -> String {
        if m >= 1000 { return String(format: "%.1f km", m / 1000.0) }
        return "\(Int(m.rounded())) m"
    }
}

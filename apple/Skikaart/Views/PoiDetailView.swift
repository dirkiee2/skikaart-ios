import CoreLocation
import SwiftUI
import UIKit

/// Plek-detailscherm (hut, restaurant, uitzichtpunt, EHBO, toilet): hoogte, ligging, route en ShareLink.
struct PoiDetailView: View {
    @Bindable var model: AppModel
    let poi: Poi
    @Environment(\.colorScheme) private var colorScheme

    @State private var kindLabel = "Plek"
    @State private var elevation: Int?
    @State private var shareText: String?

    private var whereText: String {
        if let near = poi.near, !near.isEmpty {
            return "bij \(near)"
        }
        if poi.onSlope == true {
            return "op de berg"
        }
        if poi.onSlope == false {
            return "buiten de pistes"
        }
        return model.activeArea?.n ?? "in het gebied"
    }

    private var distanceToUserText: String? {
        guard let user = model.location.lastCoordinate else { return nil }
        let d = CLLocation(latitude: user.latitude, longitude: user.longitude)
            .distance(from: CLLocation(latitude: poi.lat, longitude: poi.lon))
        if d >= 1000 { return String(format: "%.1f km", d / 1000.0) }
        return "\(Int(d.rounded())) m"
    }

    var body: some View {
        let iconColor = PoiSymbol.color(for: poi.kind, dark: colorScheme == .dark)
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: PoiSymbol.systemName(for: poi.kind))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(iconColor)
                        .frame(width: 36, height: 36)
                        .background(iconColor.opacity(0.18), in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(poi.name)
                            .font(.headline)
                        Text("\(kindLabel) · \(whereText)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    let isFav = model.isFavoritePlace(poi.id)
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy) {
                            model.toggleFavoritePlace(poi)
                        }
                    } label: {
                        Image(systemName: isFav ? "star.fill" : "star")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isFav ? Color.orange : Color.primary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(isFav ? "Verwijder uit bewaarde plekken" : "Bewaar plek")
                    .accessibilityIdentifier("poi.favoriteButton")
                }
                .padding(.vertical, 2)

                HStack(spacing: 10) {
                    Button {
                        model.openRoute(to: RouteEndpoint(label: poi.name, lon: poi.lon, lat: poi.lat))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.turn.up.right")
                            Text("Route hierheen")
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

            PlaceActionsSection(model: model, name: poi.name, kind: poi.kind, lon: poi.lon, lat: poi.lat)

            Section {
                HStack {
                    MetricColumn(label: "Hoogte", value: elevation.map { "\($0) m" } ?? "…")
                    Divider()
                    if let dist = distanceToUserText {
                        MetricColumn(label: "Afstand tot jou", value: dist)
                    } else {
                        MetricColumn(label: "Ligging", value: poi.onSlope == false ? "Buiten pistes" : "In het gebied")
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Text("Uit OpenStreetMap. Openingstijden staan hier niet bij; controleer die ter plekke.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle(poi.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: poi.id) {
            await loadPoiData()
        }
    }

    private func loadPoiData() async {
        model.flyTo(lon: poi.lon, lat: poi.lat, zoom: 15.5, animated: true)
        elevation = poi.ele
        if let core = model.core {
            kindLabel = (try? await core.poiKindLabel(poi.kind)) ?? "Plek"
            let payload = SharedPayload(
                kind: "plek",
                lon: poi.lon,
                lat: poi.lat,
                name: poi.name,
                area: model.activeArea?.id
            )
            if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
                let areaName = model.activeArea?.n ?? "Skikaart"
                shareText = "\(poi.name) (\(areaName)): \(url)"
            }
        }
        if elevation == nil, let h = await model.dem.elevation(lon: poi.lon, lat: poi.lat) {
            elevation = Int(h.rounded())
        }
    }
}

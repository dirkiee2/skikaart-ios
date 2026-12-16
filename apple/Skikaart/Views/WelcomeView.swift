import SwiftUI

struct WelcomeView: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            if model.resumeArea == nil && !model.isBootstrapping {
                Section { AreaWelcome(model: model) }
            }
            if let err = model.errorMessage {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(SkikaartColor.warn)
                }
            }

            if !model.myAreas.isEmpty {
                Section {
                    ForEach(model.myAreas) { area in
                        AreaRowButton(model: model, area: area)
                    }
                } header: {
                    Text("Mijn skigebieden")
                } footer: {
                    Text("Favorieten en offline bewaarde gebieden. Veeg naar links om een favoriet te maken of te verwijderen.")
                }
            }

            if !model.recentAreas.isEmpty {
                Section("Recent bekeken") {
                    ForEach(model.recentAreas) { area in
                        AreaRowButton(model: model, area: area)
                    }
                }
            }

            if !model.nearbyToUserAreas.isEmpty {
                Section("In de buurt") {
                    ForEach(model.nearbyToUserAreas) { entry in
                        AreaRowButton(model: model, area: entry.area, distanceKm: entry.km)
                    }
                }
            }

            Section("Grootste skigebieden") {
                if model.isBootstrapping {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Skigebieden laden…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(model.biggestAreas) { area in
                        AreaRowButton(model: model, area: area)
                    }
                }
            }

            Section {
                Text("Zoom in op de kaart om pistes, liften en plekken te zien. Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap, ondergrond via OpenFreeMap.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 24)
    }
}

/// Rij met een skigebied die het gebied opent; veeg naar links voor favoriet.
struct AreaRowButton: View {
    let model: AppModel
    let area: SkiArea
    var distanceKm: Double?

    var body: some View {
        let isFavorite = model.isFavorite(area.id)
        Button {
            model.openArea(area)
        } label: {
            AreaSummaryRow(
                area: area,
                isFavorite: isFavorite,
                isOffline: model.isSavedOffline(area.id),
                distanceKm: distanceKm
            )
        }
        .tint(.primary)
        .accessibilityIdentifier("area.row.\(area.id)")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                model.toggleFavorite(area.id)
            } label: {
                Label(isFavorite ? "Geen favoriet" : "Favoriet", systemImage: isFavorite ? "star.slash.fill" : "star.fill")
            }
            .tint(.orange)
        }
        .contextMenu {
            Button {
                model.toggleFavorite(area.id)
            } label: {
                Label(isFavorite ? "Verwijder uit favorieten" : "Zet bij favorieten", systemImage: isFavorite ? "star.slash" : "star")
            }
        }
    }
}

struct AreaSummaryRow: View {
    let area: SkiArea
    var isFavorite = false
    var isOffline = false
    var distanceKm: Double?

    private var subtitle: String {
        var parts = [area.c, area.r].filter { !$0.isEmpty }
        if let distanceKm {
            parts.append("\(Int(distanceKm.rounded())) km hiervandaan")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(area.n)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Favoriet")
                    }
                    if isOffline {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption)
                            .foregroundStyle(SkikaartColor.ok)
                            .accessibilityLabel("Offline bewaard")
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text("\(Int(area.km.rounded())) km")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(Int(area.km.rounded())) kilometer piste")
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}

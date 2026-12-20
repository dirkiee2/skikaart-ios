import SwiftUI
import UIKit

/// Tabblad "Bewaard": favoriete skigebieden, favoriete hutten/plekken, offline kaartbeheer (MB) en recent bekeken.
struct SavedView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var pendingDeleteAreaId: String?

    private var offlineRecordsSorted: [OfflineRecord] {
        model.offline.records.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private var totalOfflineBytes: Int64 {
        model.offline.records.values.reduce(0) { $0 + $1.bytes }
    }

    private var isEmptyEverything: Bool {
        model.favoriteAreas.isEmpty
            && model.favoritePlaces.isEmpty
            && offlineRecordsSorted.isEmpty
            && model.recentAreas.isEmpty
    }

    var body: some View {
        List {
            if isEmptyEverything {
                Section {
                    ContentUnavailableView {
                        Label("Nog niets bewaard", systemImage: "star")
                    } description: {
                        Text("Tik op de ster bij een skigebied of hut, of bewaar een gebied voor offline gebruik op de berg.")
                    } actions: {
                        Button("Zoek een skigebied") {
                            model.openSearch()
                        }
                        .buttonStyle(.glassProminent)
                        .accessibilityIdentifier("saved.searchButton")
                    }
                }
                .listRowBackground(Color.clear)
            }

            if !model.favoriteAreas.isEmpty {
                Section("Favoriete skigebieden") {
                    ForEach(model.favoriteAreas) { area in
                        savedAreaRow(area: area)
                    }
                }
            }

            if !model.favoritePlaces.isEmpty {
                Section("Favoriete hutten & plekken") {
                    ForEach(model.favoritePlaces) { place in
                        savedPlaceRow(place: place)
                    }
                }
            }

            Section {
                if offlineRecordsSorted.isEmpty {
                    Label("Nog geen gebieden offline bewaard. Open een gebied en tik op \"Download\".", systemImage: "arrow.down.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(offlineRecordsSorted) { rec in
                        offlineRecordRow(rec)
                    }
                }
            } header: {
                Text("Offline kaarten")
            } footer: {
                if !offlineRecordsSorted.isEmpty {
                    Text("Totaal \(formatMB(totalOfflineBytes)) op dit toestel. Tik op een gebied om de bestanden te controleren. Veeg naar links voor bijwerken of verwijderen.")
                }
            }

            if !model.recentAreas.isEmpty {
                Section("Recent bekeken") {
                    ForEach(model.recentAreas) { area in
                        AreaRowButton(model: model, area: area)
                    }
                }
            }

            if !model.biggestAreas.isEmpty {
                Section("Populaire skigebieden") {
                    ForEach(model.biggestAreas.prefix(8)) { area in
                        AreaRowButton(model: model, area: area)
                    }
                }
            }

            AboutSection()
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("Bewaard")
        .navigationBarTitleDisplayMode(.large)
    }

    private func savedAreaRow(area: SkiArea) -> some View {
        let skiedCount = model.skiedRuns.skiedCount(in: area.id)
        return Button {
            model.openArea(area)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                AreaSummaryRow(
                    area: area,
                    isFavorite: true,
                    isOffline: model.isSavedOffline(area.id)
                )
                if skiedCount > 0 {
                    Label("\(skiedCount) \(skiedCount == 1 ? "piste" : "pistes") geskied", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SkikaartColor.ok)
                }
            }
        }
        .tint(.primary)
        .accessibilityIdentifier("saved.area.\(area.id)")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                model.toggleFavorite(area.id)
            } label: {
                Label("Verwijder", systemImage: "star.slash.fill")
            }
        }
    }

    private func savedPlaceRow(place: SavedPlace) -> some View {
        let iconColor = PoiSymbol.color(for: place.kind, dark: colorScheme == .dark)
        let subParts = [place.areaName, place.near, place.ele.map { "\($0) m" }].compactMap { $0 }.filter { !$0.isEmpty }
        return Button {
            model.openSavedPlace(place)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: PoiSymbol.systemName(for: place.kind))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !subParts.isEmpty {
                        Text(subParts.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 2)
        }
        .tint(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                model.removeFavoritePlace(id: place.id)
            } label: {
                Label("Verwijder", systemImage: "trash")
            }
        }
    }

    private func offlineRecordRow(_ rec: OfflineRecord) -> some View {
        let isDownloading = model.offline.progress?.areaId == rec.areaId
        let area = model.area(byId: rec.areaId)

        return Button {
            if let area {
                model.openArea(area)
                model.openOffline()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    if isDownloading {
                        ProgressView()
                            .frame(width: 24, height: 24)
                    } else if rec.isFull {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(SkikaartColor.ok)
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(SkikaartColor.warn)
                            .frame(width: 24, height: 24)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(rec.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if model.offline.checking == rec.areaId {
                            Text("Bestanden controleren…").font(.subheadline)
                        } else if model.offline.verified.contains(rec.areaId), rec.isFull {
                            Label("Lokaal gecontroleerd", systemImage: "checkmark")
                                .font(.subheadline).foregroundStyle(SkikaartColor.ok)
                        } else if rec.isPartial {
                            Text("Deels offline · vul aan op wifi")
                                .font(.subheadline)
                                .foregroundStyle(SkikaartColor.warn)
                        }
                        Text("\(formatDate(rec.savedAt)) · \(formatMB(rec.bytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                if let prog = model.offline.progress, prog.areaId == rec.areaId {
                    ProgressView(value: prog.overallFraction)
                        .tint(Color.accentColor)
                }
            }
            .padding(.vertical, 2)
        }
        .tint(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingDeleteAreaId = rec.areaId
            } label: {
                Label("Verwijder", systemImage: "trash")
            }

            if let area {
                Button {
                    model.saveAreaOffline(area)
                } label: {
                    Label("Bijwerken", systemImage: "arrow.clockwise")
                }
                .tint(Color.accentColor)
            }
        }
        .confirmationDialog(
            "Offline kaart van \(rec.name) verwijderen?",
            isPresented: Binding(
                get: { pendingDeleteAreaId == rec.areaId },
                set: { if !$0 { pendingDeleteAreaId = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Verwijderen", role: .destructive) {
                model.removeAreaOffline(rec.areaId)
            }
            Button("Annuleer", role: .cancel) {}
        }
    }

    private func formatMB(_ bytes: Int64) -> String {
        let mb = max(1, Int((Double(bytes) / 1_048_576.0).rounded()))
        return "\(mb) MB"
    }

    private func formatDate(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "d MMM"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000.0))
    }
}

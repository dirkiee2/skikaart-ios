import SwiftUI

/// Scherm "Offline bewaren": downloadvoortgang (gegevens + kaart), herstel van ontbrekende delen en verwijderen.
struct OfflineView: View {
    @Bindable var model: AppModel
    @State private var confirmDelete = false

    private var area: SkiArea? { model.activeArea }

    private var record: OfflineRecord? {
        guard let area else { return nil }
        return model.offline.record(for: area.id)
    }

    private var activeProgress: OfflineProgressState? {
        guard let area, let p = model.offline.progress, p.areaId == area.id else { return nil }
        return p
    }

    private var errorText: String? {
        guard let area else { return nil }
        return model.offline.errorByArea[area.id]
    }

    private var dateFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "d MMMM"
        return f
    }

    var body: some View {
        List {
            if let area {
                statusSection(area: area)

                if let err = errorText {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(SkikaartColor.warn)
                            Button("Opnieuw proberen") {
                                if record?.isPartial == true {
                                    model.retryActiveAreaOfflineMissing()
                                } else {
                                    model.saveActiveAreaOffline()
                                }
                            }
                            .buttonStyle(.glass)
                            .tint(.primary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                actionsSection(area: area)

                Section("Wat wordt bewaard?") {
                    Label("Basiskaart en reliëf (zoom 10–15)", systemImage: "map")
                    Label("Alle pistes, liften en namen", systemImage: "figure.skiing.downhill")
                    Label("Hutten, restaurants en plekken", systemImage: "fork.knife")
                    Label("Hoogtetegels voor profielen en routeplanner", systemImage: "mountain.2")
                }
                .font(.subheadline)
            } else {
                ContentUnavailableView(
                    "Geen gebied geopend",
                    systemImage: "arrow.down.circle",
                    description: Text("Open eerst een skigebied om het offline te bewaren.")
                )
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle("Offline bewaren")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statusSection(area: SkiArea) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    statusIcon
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle(area: area))
                            .font(.headline)
                        Text(statusSubtitle(area: area))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if let prog = activeProgress {
                    ProgressView(value: prog.overallFraction)
                        .tint(Color.accentColor)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if activeProgress != nil {
            ProgressView()
                .frame(width: 32, height: 32)
        } else if record?.isFull == true {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(SkikaartColor.ok)
                .frame(width: 32, height: 32)
        } else if record?.isPartial == true {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(SkikaartColor.warn)
                .frame(width: 32, height: 32)
        } else {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32)
        }
    }

    private func statusTitle(area: SkiArea) -> String {
        if let prog = activeProgress {
            if prog.mode == .missing {
                return "Ontbrekende gegevens ophalen… \(prog.percent)%"
            }
            return prog.phase == .data
                ? "Pistes en hoogtes… \(prog.percent)%"
                : "Kaart downloaden… \(prog.percent)%"
        }
        if record?.isFull == true { return "Offline bewaard" }
        if record?.isPartial == true { return "Gedeeltelijk offline bewaard" }
        return "\(area.n) offline bewaren"
    }

    private func statusSubtitle(area: SkiArea) -> String {
        if let prog = activeProgress {
            if prog.phase == .map && prog.bytes > 0 {
                return "\(formatMB(prog.bytes)) binnen · laat de app open."
            }
            return "Laat de app even open tijdens het downloaden."
        }
        if let rec = record, rec.isFull {
            let date = dateFormatter.string(from: Date(timeIntervalSince1970: rec.savedAt / 1000.0))
            return "Op \(date) · \(formatMB(rec.bytes)) · kaart, pistes, plekken en hoogtes"
        }
        if let rec = record, rec.isPartial {
            return "Kaart en pistes staan erop, maar \(rec.issues.joined(separator: " en ")) misten."
        }
        let est = OfflineStore.estimateMB(for: area)
        return "Voor op de berg zonder bereik · ongeveer \(est) MB (aanrader op wifi)."
    }

    private func actionsSection(area: SkiArea) -> some View {
        Section {
            if activeProgress != nil {
                Text("Bezig met bewaren…")
                    .foregroundStyle(.secondary)
            } else if let rec = record, rec.isPartial {
                Button {
                    model.retryActiveAreaOfflineMissing()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("Ontbrekende delen opnieuw")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)

                Button {
                    model.saveActiveAreaOffline()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle")
                        Text("Alles bijwerken")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(.primary)

                deleteButton(area: area)
            } else if let rec = record, rec.isFull {
                Button {
                    model.saveActiveAreaOffline()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("Bijwerken")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("offline.updateButton")

                deleteButton(area: area)
            } else {
                Button {
                    model.saveActiveAreaOffline()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Bewaar voor offline")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("offline.saveButton")
            }
        }
    }

    private func deleteButton(area: SkiArea) -> some View {
        // Bevestigingsdialoog hangt aan de knop zelf (Liquid Glass-regel §5.4) en is nooit prominent.
        Button(role: .destructive) {
            confirmDelete = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                Text("Verwijder offline kaart")
            }
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(
            "Offline kaart van \(area.n) verwijderen?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Verwijderen", role: .destructive) {
                model.removeActiveAreaOffline()
            }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Je kunt dit skigebied later altijd opnieuw bewaren.")
        }
    }

    private func formatMB(_ bytes: Int64) -> String {
        let mb = max(1, Int((Double(bytes) / 1_048_576.0).rounded()))
        return "\(mb) MB"
    }
}

import CoreLocation
import SwiftUI
import UIKit

/// Scherm "Familie": groep aanmaken of meedoen, uitnodigen via ShareLink, ontmoetingspunt, leden en dagplanning.
struct FamilyView: View {
    @Bindable var model: AppModel
    let initialInviteCode: String?

    @State private var memberName = ""
    @State private var joinCode = ""
    @State private var missingNameAlert = false
    @State private var confirmLeave = false

    private var fam: FamilyModel { model.family }

    var body: some View {
        List {
            if fam.creds == nil {
                setupSections
            } else if let st = fam.state {
                groupSections(state: st)
            } else {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Familiegroep laden…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle(fam.state?.group.name ?? "Familie")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if joinCode.isEmpty {
                joinCode = initialInviteCode ?? fam.pendingInviteCode ?? ""
            }
            if fam.creds != nil {
                Task { await fam.refresh() }
            }
        }
    }

    @ViewBuilder
    private var setupSections: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label("Zie elkaar live op de kaart", systemImage: "person.2.fill")
                Label("Spreek samen een ontmoetingspunt af", systemImage: "mappin.and.ellipse")
                Label("Maak samen een dagplanning", systemImage: "checklist")
            }
            .font(.subheadline.weight(.medium))
            .padding(.vertical, 4)
        }

        Section("Jouw naam") {
            TextField("Bijv. Lisa", text: $memberName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .accessibilityIdentifier("family.nameField")
        }

        Section("Meedoen met een groep") {
            TextField("Code (bijv. K7P-4QX)", text: $joinCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .accessibilityIdentifier("family.codeField")

            Button {
                let clean = memberName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else {
                    missingNameAlert = true
                    return
                }
                Task { await fam.joinGroup(code: joinCode, memberName: clean) }
            } label: {
                Text(fam.isLoading ? "Bezig…" : "Doe mee")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(fam.isLoading || joinCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("family.joinButton")
            .alert("Vul je naam in", isPresented: $missingNameAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Zo ziet je familie wie je bent op de kaart.")
            }
        }

        if let err = fam.errorMessage {
            Section {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.warn)
            }
        }

        Section("Of begin zelf") {
            Button {
                let clean = memberName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else {
                    missingNameAlert = true
                    return
                }
                Task { await fam.createGroup(memberName: clean) }
            } label: {
                Text(fam.isLoading ? "Bezig…" : "Nieuwe groep maken")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .disabled(fam.isLoading)
            .accessibilityIdentifier("family.createButton")
        }

        Section {
            Text("De groep bewaart alleen je naam, je laatste positie (hooguit 12 uur) en wat jullie delen. Na 30 dagen zonder gebruik wordt alles gewist.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func groupSections(state st: FamilyState) -> some View {
        if let err = fam.errorMessage {
            Section {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.warn)
            }
        }

        Section {
            LabeledContent("Groepscode", value: st.group.code)
                .font(.body.monospaced())
            LabeledContent("Leden", value: "\(st.members.count)")
            if let shareText = fam.inviteShareText {
                ShareLink(item: shareText) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Nodig familie uit")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
        }

        Section("Ontmoetingspunt") {
            if let meet = st.meet {
                let setter = st.members.first(where: { $0.id == meet.by })?.name ?? "iemand"
                VStack(alignment: .leading, spacing: 10) {
                    Text("Verzamelen om \(meet.time)")
                        .font(.headline)
                        .monospacedDigit()
                    Text("\(meet.name) · gezet door \(setter)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            model.openRoute(to: RouteEndpoint(label: meet.name, lon: meet.lon, lat: meet.lat))
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.turn.up.right")
                                Text("Route hierheen")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(model.activeArea == nil)

                        Button("Verwijder") {
                            Task { await fam.clearMeet() }
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text("Nog geen ontmoetingspunt. Kies een piste, lift of hut en tik op \"Ontmoetingspunt\".")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        Section("Wie is waar") {
            ForEach(st.members) { m in
                let isYou = (m.id == st.you)
                Button {
                    guard let pos = m.pos else { return }
                    model.flyTo(lon: pos.lon, lat: pos.lat, zoom: 15.0, animated: true)
                    model.sheetDetent = .height(152)
                } label: {
                    HStack(spacing: 12) {
                        Text(String(m.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color(hex: m.color).opacity(m.pos != nil ? 1.0 : 0.45), in: .circle)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(m.name)\(isYou ? " (jij)" : "")")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(memberSubtitle(m, isYou: isYou))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if m.pos != nil {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .disabled(m.pos == nil)
            }
        }

        Section("Dagplanning") {
            if st.plan.isEmpty {
                Text("Nog niets gepland. Zet pistes, liften of hutten erop met \"Op de dagplanning\".")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(st.plan) { item in
                    let byName = st.members.first(where: { $0.id == item.by })?.name ?? "iemand"
                    HStack(spacing: 12) {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            Task { await fam.togglePlan(id: item.id) }
                        } label: {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(item.done ? SkikaartColor.ok : .secondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.done ? "\(item.label), voltooid" : "\(item.label), niet voltooid")

                        Button {
                            model.flyTo(lon: item.lon, lat: item.lat, zoom: 15.0, animated: true)
                            model.sheetDetent = .height(152)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                    .font(.body.weight(.medium))
                                    .strikethrough(item.done)
                                    .foregroundStyle(item.done ? .secondary : .primary)
                                Text("van \(byName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            Task { await fam.removePlan(id: item.id) }
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Verwijder \(item.label)")
                    }
                }
            }
        }

        Section("Instellingen") {
            Toggle(
                "Deel mijn locatie met de familie",
                isOn: Binding(
                    get: { fam.shareLocation },
                    set: { fam.setShareLocation($0) }
                )
            )

            // Bevestigingsdialoog hangt aan de knop zelf (§5.4) en is nooit prominent.
            Button(role: .destructive) {
                confirmLeave = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                    Text("Groep verlaten")
                }
            }
            .confirmationDialog("Groep verlaten?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Verlaten", role: .destructive) {
                    Task { await fam.leaveGroup() }
                }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("Je kunt later opnieuw meedoen met de groepscode.")
            }
        }
    }

    private func memberSubtitle(_ m: FamilyMember, isYou: Bool) -> String {
        guard let pos = m.pos else { return "Locatie nog niet gedeeld" }
        var parts: [String] = []
        if !isYou, let user = model.location.lastCoordinate {
            let d = CLLocation(latitude: user.latitude, longitude: user.longitude)
                .distance(from: CLLocation(latitude: pos.lat, longitude: pos.lon))
            parts.append(d >= 1000 ? String(format: "%.1f km van jou", d / 1000.0) : "\(Int(d.rounded())) m van jou")
        } else {
            parts.append("Op de kaart")
        }
        parts.append(FamilyClient.ago(tsMs: pos.ts))
        return parts.joined(separator: " · ")
    }
}

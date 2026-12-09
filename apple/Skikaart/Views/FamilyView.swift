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
    @State private var memberToRemove: FamilyMember?
    @Environment(\.openURL) private var openURL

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
                    if let err = fam.errorMessage {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(SkikaartColor.warn)
                    }
                }
                // Verlaten blijft bereikbaar, ook als de groepsgegevens niet laden.
                leaveSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(fam.state?.group.name ?? "Familie")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            if joinCode.isEmpty {
                joinCode = initialInviteCode ?? fam.pendingInviteCode ?? ""
            }
            if fam.creds != nil {
                Task { await fam.refresh() }
            }
        }
        .onChange(of: fam.pendingInviteCode) { _, newCode in
            if let newCode, !newCode.isEmpty {
                joinCode = newCode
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
            Text("De groep bewaart je naam en wat je deelt: ontmoetingspunten, planning en berichten. Je positie alleen als je Locatie delen aanzet; die zien de anderen hooguit 12 uur. Groep verlaten wist jouw gegevens. Na 30 dagen zonder gebruik wordt de hele groep gewist.")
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

        Section {
            ForEach(st.members) { m in
                let isYou = (m.id == st.you)
                Button {
                    guard let pos = m.pos else { return }
                    model.focusMapPoint(lon: pos.lon, lat: pos.lat, zoom: 15.0)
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
                .accessibilityIdentifier("family.member.\(m.id)")
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !isYou {
                        Button(role: .destructive) {
                            memberToRemove = m
                        } label: {
                            Label("Verwijder", systemImage: "person.fill.xmark")
                        }
                        .accessibilityIdentifier("family.member.remove")
                        Button {
                            report(m)
                        } label: {
                            Label("Meld", systemImage: "exclamationmark.bubble")
                        }
                        .accessibilityIdentifier("family.member.report")
                    }
                }
                .contextMenu {
                    if !isYou {
                        Button {
                            report(m)
                        } label: {
                            Label("Meld ongewenst gedrag", systemImage: "exclamationmark.bubble")
                        }
                        Button(role: .destructive) {
                            memberToRemove = m
                        } label: {
                            Label("Verwijder uit groep", systemImage: "person.fill.xmark")
                        }
                    }
                }
                .confirmationDialog(
                    "\(m.name) uit de groep verwijderen?",
                    isPresented: Binding(
                        get: { memberToRemove?.id == m.id },
                        set: { if !$0 { memberToRemove = nil } }
                    ),
                    titleVisibility: .visible
                ) {
                    Button("Verwijder", role: .destructive) {
                        Task { await fam.removeMember(id: m.id) }
                    }
                    Button("Annuleer", role: .cancel) {}
                } message: {
                    Text("Naam, positie, ontmoetingspunten, planning en berichten van \(m.name) worden van de server gewist.")
                }
            }
        } header: {
            Text("Wie is waar")
        } footer: {
            Text("Veeg een lid naar links om ongewenst gedrag te melden of iemand uit de groep te verwijderen.")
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
                            model.focusMapPoint(lon: item.lon, lat: item.lat, zoom: 15.0)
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

        Section {
            Toggle(
                "Deel mijn locatie met de familie",
                isOn: Binding(
                    get: { fam.shareLocation },
                    set: { fam.setShareLocation($0) }
                )
            )
            .accessibilityIdentifier("family.shareLocationToggle")
        } header: {
            Text("Instellingen")
        } footer: {
            Text("Staat uit tot je het zelf aanzet. Aan: tijdens een skidag zien de anderen waar je bent.")
        }

        leaveSection
    }

    /// *Groep verlaten* met bevestiging, foutmelding en opnieuw proberen.
    @ViewBuilder
    private var leaveSection: some View {
        Section {
            if let leaveErr = fam.leaveErrorMessage {
                Label(leaveErr, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.warn)
                    .accessibilityIdentifier("family.leaveError")
                Button("Melding sluiten") {
                    fam.dismissLeaveError()
                }
            }

            // Bevestigingsdialoog hangt aan de knop zelf (§5.4) en is nooit prominent.
            Button(role: .destructive) {
                confirmLeave = true
            } label: {
                HStack(spacing: 6) {
                    if fam.isLeaving {
                        ProgressView()
                    } else {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                    }
                    Text(fam.leaveErrorMessage == nil ? "Groep verlaten" : "Opnieuw proberen te verlaten")
                }
            }
            .disabled(fam.isLeaving)
            .accessibilityIdentifier("family.leaveButton")
            .confirmationDialog("Groep verlaten?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Verlaten", role: .destructive) {
                    Task { await fam.leaveGroup() }
                }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("Je naam, positie, ontmoetingspunten, planning en berichten worden van de server gewist. Je kunt later opnieuw meedoen met de groepscode.")
            }
        }
    }

    private func report(_ member: FamilyMember) {
        if let url = fam.reportURL(for: member) {
            openURL(url)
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

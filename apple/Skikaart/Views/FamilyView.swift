import CoreLocation
import SwiftUI
import UIKit

/// Scherm "Familie": groep aanmaken of meedoen, uitnodigen via ShareLink, ontmoetingspunt, leden en dagplanning.
struct FamilyView: View {
    @Bindable var model: AppModel
    let initialInviteCode: String?

    @State private var confirmRotation = false
    @State private var showInvitation = false
    @State private var memberName = ""
    @State private var joinCode = ""
    @State private var missingNameAlert = false
    @State private var confirmClearMeet = false
    @State private var preparingRoute = false
    @State private var locating = false
    @State private var missingLocation = false
    @State private var confirmLeave = false
    @State private var changeBlock: BlockChoice?
    private struct BlockChoice: Identifiable {
        let id: String
        let label: String
        let enabled: Bool
    }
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
        .confirmationDialog(changeBlock?.label ?? "", isPresented: Binding(
            get: { changeBlock != nil }, set: { if !$0 { changeBlock = nil } }
        ), titleVisibility: .visible, presenting: changeBlock) { choice in
            Button(choice.enabled ? "Blokkeer lid" : "Deblokkeer", role: .destructive) {
                Task { await fam.perform(.block(choice.id, choice.enabled)) }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { choice in
            Text(choice.enabled
                 ? "Na bevestiging door de server zien jullie elkaars locatie, berichten en plannen niet meer bij verversen. Eerdere gegevens kunnen op apparaten blijven staan. De blokkade geldt voor dit lidmaatschap. Andere leden blijven je zien als je deelt."
                 : "Jullie kunnen elkaars bijdragen en gedeelde locaties weer zien, ook eerdere metingen. Controleer eerst of je locatie delen aan wilt laten.")
        }
        .sheet(isPresented: $showInvitation) {
            if let code = fam.state?.inviteCode { FamilyInviteView(code: code) }
        }
        .alert("Groep niet bijgewerkt", isPresented: Binding(
            get: { fam.actionError != nil },
            set: { if !$0 { fam.actionError = nil } }
        )) {
            Button("Sluiten", role: .cancel) {}
        } message: { Text(fam.actionError ?? "") }
        .refreshable { await fam.refresh() }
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
            Text("De groep bewaart je naam en wat je deelt: ontmoetingspunten, planning en berichten. Je positie alleen als je die zelf één keer deelt of live delen aanzet. Die zien de anderen hooguit 12 uur. Groep verlaten wist jouw gegevens. Na 30 dagen zonder gebruik wordt de hele groep gewist.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func groupSections(state st: FamilyState) -> some View {
        if let err = fam.errorMessage {
            Section {
                Label(err, systemImage: fam.refreshFailed ? "wifi.exclamationmark" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.warn)
                if fam.refreshFailed, let last = fam.lastRefresh {
                    Text("Laatst bijgewerkt om \(last, style: .time)").font(.footnote)
                }
                Button("Opnieuw proberen") { Task { await fam.refresh() } }
            }
        }

        Section("Ontmoetingspunt") {
            if let meet = st.meet {
                let setter = st.members.first(where: { $0.id == meet.by })?.name ?? "iemand"
                VStack(alignment: .leading, spacing: 10) {
                    if !meet.isToday {
                        Label("Oud ontmoetingspunt · \(meet.createdAt.dutch(date: .abbreviated, time: .omitted))", systemImage: "calendar.badge.exclamationmark")
                            .font(.subheadline)
                            .foregroundStyle(SkikaartColor.warn)
                    }
                    Text(meet.isToday ? "Verzamelen om \(meet.time)" : "Afgesproken om \(meet.time)")
                        .font(.headline)
                        .monospacedDigit()
                    Text("\(meet.name) · gezet door \(setter)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if meet.isToday {
                        if let id = meet.meetingId {
                            attendance(st, id: id, coming: meet.coming ?? [])
                            if let scheduled = meet.scheduled(), scheduled.addingTimeInterval(1800) > Date() {
                                arrivalControls(id: id)
                            }
                        }
                        Button {
                            model.focusMapPoint(lon: meet.lon, lat: meet.lat, zoom: 15)
                        } label: {
                            Label("Toon op kaart", systemImage: "map").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        Button {
                            preparingRoute = true
                            Task {
                                await model.routeToMeeting(meet)
                                preparingRoute = false
                            }
                        } label: {
                            Label(preparingRoute ? "Route voorbereiden…" : "Route hierheen", systemImage: "arrow.turn.up.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(preparingRoute)
                        .accessibilityIdentifier("family.meetRoute")
                        Text("Bekijk je geschatte aankomsttijd in de routeplanner.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Verwijder afspraak", role: .destructive) { confirmClearMeet = true }
                        .buttonStyle(.borderless)
                        .confirmationDialog("Afspraak voor iedereen verwijderen?", isPresented: $confirmClearMeet, titleVisibility: .visible) {
                            Button("Verwijder", role: .destructive) { Task { await fam.clearMeet() } }
                            Button("Annuleer", role: .cancel) {}
                        }
                }
                .padding(.vertical, 4)
            } else {
                Text("Nog geen ontmoetingspunt. Kies een piste, lift of hut en tik op \"Ontmoetingspunt\".")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        if st.adminId != nil { quickMessages(st) }

        Section {
            Toggle(
                "Deel mijn locatie met de familie",
                isOn: Binding(
                    get: { fam.shareLocation },
                    set: { fam.setShareLocation($0) }
                )
            )
            .accessibilityIdentifier("family.shareLocationToggle")
            if fam.shareLocation && !model.track.isRecording {
                Button("Naar mijn skidag") { model.openTrack() }
            }
        } header: {
            Text("Mijn locatie")
        } footer: {
            if !fam.shareLocation {
                Text("Live delen staat uit. Eerder gedeelde posities blijven tot 12 uur zichtbaar.")
            } else if !model.track.isRecording {
                Text("Delen staat klaar. Start een skidag om je positie door te geven.")
            } else if model.track.isPaused {
                Text("Je skidag staat op pauze. Delen gaat verder zodra je hervat. Je laatst gedeelde positie blijft tot 12 uur zichtbaar.")
            } else if fam.deliveryFailed {
                Text("Positie niet verzonden. Bij nieuwe GPS-metingen proberen we het opnieuw. De wachttijd loopt op tot één minuut.")
            } else if let last = fam.lastDelivery {
                Text("Laatste positie verzonden om \(last, style: .time).")
            } else {
                Text("Wachten op de eerste bevestigde positie…")
            }
        }

        Section {
            Button {
                locating = true
                Task {
                    missingLocation = await model.location.requestCurrentLocation() == nil
                    locating = false
                }
            } label: {
                Label(locating ? "Locatie bepalen…" : "Afstanden bijwerken", systemImage: "location")
                    .frame(minHeight: 44)
            }
            .disabled(locating || preparingRoute)
            .accessibilityIdentifier("family.distances")
            if missingLocation {
                if model.location.showsUserLocation {
                    Text("Geen nauwkeurige meting. Probeer het buiten opnieuw.").font(.footnote)
                } else {
                    Button("Sta locatie toe in Instellingen") { openSettings() }
                }
            }
            ForEach(st.members) { m in
                let isYou = (m.id == st.you)
                TimelineView(.periodic(from: .now, by: 10)) { tick in
                    memberRow(m, isYou: isYou, admin: st.adminId == m.id, now: tick.date)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !isYou {
                        if st.blockedIds != nil { blockButton(m) }
                        if st.isAdmin {
                            Button(role: .destructive) { memberToRemove = m } label: {
                                Label("Verwijder", systemImage: "person.fill.xmark")
                            }
                            .accessibilityIdentifier("family.member.remove")
                        }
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
                        if st.blockedIds != nil { blockButton(m) }
                        Button {
                            report(m)
                        } label: {
                            Label("Meld ongewenst gedrag", systemImage: "exclamationmark.bubble")
                        }
                        if st.isAdmin {
                            Button(role: .destructive) { memberToRemove = m } label: {
                                Label("Verwijder uit groep", systemImage: "person.fill.xmark")
                            }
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
                    Text("Naam, positie, ontmoetingspunten, planning en berichten van \(m.name) worden van de server gewist. De uitnodigingscode verandert automatisch.")
                }
            }
        } header: {
            Text("Wie is waar")
        } footer: {
            if let last = fam.lastRefresh {
                Text("Groep bijgewerkt om \(last, style: .time).")
            } else {
                Text("Opgeslagen gegevens. Wacht op verbinding om te verversen.")
            }
            Text("Afstanden zijn hemelsbreed. Bijwerken verandert je deelkeuze niet. Route gebruikt de laatst gemeten positie en volgt iemand niet live.")
            Text("Veeg een lid naar links om ongewenst gedrag te melden. De beheerder kan ook leden verwijderen.")
        }

        if let ids = st.blockedIds, !ids.isEmpty {
            Section("Geblokkeerde leden") {
                ForEach(ids, id: \.self) { id in
                    Button("Deblokkeer lid · \(id.suffix(4))") {
                        changeBlock = BlockChoice(id: id, label: "Lid \(id.suffix(4)) deblokkeren?", enabled: false)
                    }.disabled(fam.updatingGroup)
                }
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
            VStack(alignment: .leading, spacing: 5) {
                Text("Uitnodigingscode").font(.subheadline).foregroundStyle(.secondary)
                Text(st.inviteCode).font(.headline.monospaced()).textSelection(.enabled)
            }
            if st.isAdmin {
                Button("Nieuwe code maken", systemImage: "arrow.triangle.2.circlepath") { confirmRotation = true }
                    .disabled(fam.updatingGroup)
                    .confirmationDialog("Uitnodigingscode vernieuwen?", isPresented: $confirmRotation, titleVisibility: .visible) {
                        Button("Vernieuw code", role: .destructive) { Task { await fam.perform(.rotate) } }
                        Button("Annuleer", role: .cancel) {}
                    } message: {
                        Text("Oude codes, links en QR-codes vervallen. Alle huidige leden blijven in de groep.")
                    }
                Text("Als je vertrekt, wordt het langst aanwezige lid beheerder.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            LabeledContent("Leden", value: "\(st.members.count)")
            Button {
                showInvitation = true
            } label: {
                Label("Toon QR-code", systemImage: "qrcode")
            }
            .accessibilityIdentifier("family.qrCode")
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

        leaveSection
    }

    private func attendance(_ st: FamilyState, id: String, coming: [String]) -> some View {
        let names = st.members.filter { coming.contains($0.id) }.map { $0.id == st.you ? "Jij" : $0.name }
        let attending = coming.contains(st.you)
        return VStack(alignment: .leading, spacing: 8) {
            if !names.isEmpty {
                Text("Onderweg · " + names.joined(separator: ", ")).font(.subheadline.weight(.medium))
            }
            Button {
                Task { await fam.perform(.respond(id, !attending)) }
            } label: {
                Label(attending ? "Toezegging intrekken" : "Ik kom eraan",
                      systemImage: attending ? "checkmark.circle.fill" : "figure.skiing.downhill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(fam.updatingGroup)
            .accessibilityIdentifier("family.attend")
        }
    }

    private func quickMessages(_ st: FamilyState) -> some View {
        Section {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(st.members) { member in
                        if let message = member.quick, let kind = message.visible(at: tick.date) {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(member.id == st.you ? "Jij" : member.name).bold()
                                    Text(kind.title)
                                    Text(Date(timeIntervalSince1970: message.ts / 1000), style: .time)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: kind.symbol).foregroundStyle(.tint) }
                            .labelStyle(.titleAndIcon)
                        }
                    }
                    Menu {
                        ForEach(FamilyQuickKind.allCases, id: \.rawValue) { kind in
                            Button(kind.title, systemImage: kind.symbol) { Task { await fam.perform(.quick(kind)) } }
                        }
                        if st.members.first(where: { $0.id == st.you })?.quick?.visible(at: tick.date) != nil {
                            Button("Mijn bericht wissen", systemImage: "trash", role: .destructive) {
                                Task { await fam.perform(.quick(nil)) }
                            }
                        }
                    } label: {
                        Label("Stuur snelbericht", systemImage: "bubble.left.and.text.bubble.right")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(fam.updatingGroup)
                    .accessibilityIdentifier("family.quick")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            Text("Snelberichten")
        } footer: {
            Text("Je laatste bericht staat hier 30 minuten. Je deelt hiermee geen locatie.")
        }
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

    private func blockButton(_ member: FamilyMember) -> some View {
        Button {
            changeBlock = BlockChoice(id: member.id, label: "\(member.name) · \(member.id.suffix(4)) blokkeren?", enabled: true)
        } label: {
            Label("Blokkeer", systemImage: "hand.raised.fill")
        }
        .disabled(fam.updatingGroup)
        .accessibilityIdentifier("family.member.block")
    }

    private func report(_ member: FamilyMember) {
        if let url = fam.reportURL(for: member) {
            openURL(url)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private func arrivalControls(id: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle("Meld binnen 200 m", isOn: Binding(
                get: { fam.arrivalAlerts.meetingID == id },
                set: { enabled in Task { await fam.setArrivalAlerts(enabled, for: id) } }
            ))
            .disabled(fam.requestingPermission)
            .accessibilityIdentifier("family.arrivals")
            Text("Eén melding per persoon die ‘Ik kom eraan’ kiest en een nauwkeurige locatie deelt. Tot 30 min na de afspraak, zolang de app open is of een skidag opneemt. Bereik nodig.")
                .font(.footnote).foregroundStyle(.secondary)
            if fam.arrivalPermissionDenied {
                Button("Sta meldingen toe in Instellingen") { openSettings() }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func memberRow(_ m: FamilyMember, isYou: Bool, admin: Bool, now: Date) -> some View {
        let pos = FamilyModel.visiblePosition(m.pos, now: now)
        let fresh = FamilyProximity.fresh(pos, at: now)
        return HStack(spacing: 10) {
            Button {
                guard let pos = FamilyModel.visiblePosition(m.pos) else { return }
                model.focusMapPoint(lon: pos.lon, lat: pos.lat, zoom: 15)
            } label: {
                HStack(spacing: 10) {
                    Text(String(m.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                        .font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color(hex: m.color).opacity(fresh == nil ? 0.45 : 1), in: .circle)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(m.name)\(isYou ? " (jij)" : "")").font(.body.weight(.medium))
                        if admin {
                            Text("Beheerder").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        if let pos {
                            if let fresh {
                                if !isYou, let origin = model.familyOrigin(at: now),
                                   let relative = origin.relative(lon: fresh.lon, lat: fresh.lat) {
                                    Text(relative.distance).font(.subheadline.bold()).monospacedDigit()
                                }
                                Text("Op de kaart · " + FamilyClient.ago(tsMs: fresh.ts, nowMs: now.timeIntervalSince1970 * 1000))
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                let date = Date(timeIntervalSince1970: pos.ts / 1000)
                                let note = now.timeIntervalSince(date) >= 180 ? "Oude positie" : "Onnauwkeurig"
                                Text("\(note) · \(date, style: .time)").font(.caption).foregroundStyle(SkikaartColor.warn)
                            }
                        } else {
                            Text("Geen gedeelde positie").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if pos != nil {
                        Image(systemName: "map").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pos == nil)
            .accessibilityIdentifier("family.member.\(m.id)")
            if !isYou, fresh != nil {
                Button {
                    preparingRoute = true
                    Task {
                        await model.routeToMember(m.id)
                        preparingRoute = false
                    }
                } label: {
                    Text("Route").frame(minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Route naar de positie van \(m.name)")
                .accessibilityIdentifier("family.route.\(m.id)")
                .disabled(preparingRoute || locating)
            }
        }
    }
}

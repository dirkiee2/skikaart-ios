import CoreLocation
import Foundation
import Observation
import UserNotifications

/// Beheert de familiegroep: peilen, live posities, ontmoetingspunt, dagplanning en lokale meldingen.
@MainActor
@Observable
public final class FamilyModel {
    private(set) var membershipSession = UUID()
    public private(set) var creds: FamilyCredentials? {
        didSet {
            if oldValue != creds {
                membershipSession = UUID()
                arrivalAlerts.listen(to: nil)
                arrivalPermissionDenied = false
                refreshFailed = false
            }
        }
    }
    public private(set) var state: FamilyState?
    public private(set) var isLoading = false
    public var errorMessage: String?
    /// Melding als *Groep verlaten* niet door de server is bevestigd; blijft staan tot een nieuwe poging of sluiten.
    public var leaveErrorMessage: String?
    public private(set) var isLeaving = false
    /// Locatie delen is opt-in per lidmaatschap.
    public private(set) var shareLocation = false
    public var pendingInviteCode: String?
    public private(set) var lastRefresh: Date?
    private(set) var refreshFailed = false
    public private(set) var lastDelivery: Date?
    public private(set) var deliveryFailed = false
    private(set) var sendTask: Task<Void, Never>?
    private var pendingPlanChanges: Set<String> = []
    private(set) var preferenceSave: Task<Void, Never>?
    private var positionSession = UUID()

    public static func visiblePosition(_ position: FamilyPosition?, now: Date = Date()) -> FamilyPosition? {
        guard let position else { return nil }
        let age = now.timeIntervalSince1970 - position.ts / 1000
        return age >= -60 && age < 12 * 3600 ? position : nil
    }

    public func endPositionSession() {
        positionSession = UUID()
        sendTask?.cancel()
        sendTask = nil
        positionRetry = PositionRetry()
        lastSentPos = nil
        lastDelivery = nil
        deliveryFailed = false
    }


    public private(set) var familyGeoJSON: String = MapSourcesSnapshot.emptyGeoJSON
    public private(set) var activeMapMemberCount = 0

    private let client: FamilyClient
    private let files: FileStore
    private var isSceneActive = true
    private var pollTask: Task<Void, Never>?
    private var storedState: FamilyState?
    private var positionRetry = PositionRetry()
    private var lastSentPos: (ts: Double, lon: Double, lat: Double)?
    private var lastNotificationPoll: Double = 0
    private var lastNotifiedEventId: Int = 0

    public init(files: FileStore = .shared, client: FamilyClient = FamilyClient()) {
        self.files = files
        self.client = client
    }

    public var inviteShareText: String? {
        guard let code = state?.inviteCode else { return nil }
        return "Doe mee met onze familiegroep in de Skikaart (code \(code)). Met de iPhone-app: tik op Familie en vul de code in. Of open: \(AppConstants.webBase.absoluteString)#familie=\(code)"
    }

    public func loadInitialState() async {
        let prefs: FamilyPrefs? = await files.readJSON("family-prefs.json", as: FamilyPrefs.self)
        guard let savedCreds: FamilyCredentials = await files.readJSON("family.json", as: FamilyCredentials.self) else {
            shareLocation = false
            return
        }
        // Alleen een keuze die aantoonbaar bij dit lidmaatschap hoort, blijft gelden.
        shareLocation = prefs?.memberId == savedCreds.memberId ? (prefs?.share ?? false) : false
        creds = savedCreds
        if let cached: FamilyState = await files.readJSON("family-state.json", as: FamilyState.self),
           cached.group.code == savedCreds.code, cached.you == savedCreds.memberId {
            storedState = cached
            state = cached
            rebuildMapOverlay()
        }
        startPolling()
    }

    public func setSceneActive(_ active: Bool) {
        isSceneActive = active
        if active {
            if creds != nil { startPolling() }
        } else {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    private(set) var arrivalAlerts = FamilyArrivalAlerts()
    private(set) var arrivalPermissionDenied = false
    private(set) var requestingPermission = false
    private var lastArrivalCheck = Date.distantPast

    func setArrivalAlerts(_ enabled: Bool, for id: String) async {
        guard !isLeaving, creds != nil, state?.meet?.meetingId == id else { return }
        guard enabled else {
            arrivalAlerts.listen(to: nil)
            return
        }
        guard !requestingPermission else { return }
        requestingPermission = true
        defer { requestingPermission = false }
        let session = membershipSession
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        guard session == membershipSession, !isLeaving, state?.meet?.meetingId == id else { return }
        arrivalPermissionDenied = granted != true
        guard granted == true else { return }
        arrivalAlerts.listen(to: id)
        await refresh()
    }

    private func notifyArrivals(in fresh: FamilyState) {
        guard fresh.you == creds?.memberId else { return }
        let names = arrivalAlerts.arrivals(in: fresh, now: Date())
        guard !names.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "Bij het ontmoetingspunt"
        content.body = names.formatted(.list(type: .and).locale(.dutch)) +
            (names.count == 1 ? " is" : " zijn") + " binnen 200 m gezien."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "skikaart-arrival-\(UUID())", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private var refreshID = UUID()

    public func refresh() async {
        guard let creds, !isLeaving else { return }
        let requestID = UUID()
        refreshID = requestID
        do {
            let fresh = try await client.getState(creds: creds)
            // Een laat antwoord voor een inmiddels vertrokken lid mag de cache niet herstellen.
            guard requestID == refreshID, self.creds == creds, !isLeaving else { return }
            lastRefresh = Date()
            refreshFailed = false
            state = fresh
            notifyArrivals(in: fresh)
            errorMessage = nil
            isLoading = false
            rebuildMapOverlay()
            if storedState != fresh {
                do {
                    try await files.writeJSON(fresh, to: "family-state.json")
                    if self.creds == creds, requestID == refreshID { storedState = fresh }
                } catch {
                    // Laat een volgend succesvol verzoek de opslag opnieuw proberen.
                    storedState = nil
                }
            }
        } catch {
            guard requestID == refreshID, self.creds == creds, !isLeaving, !Task.isCancelled else { return }
            refreshFailed = true
            rebuildMapOverlay()
            handleError(error)
        }
    }

    public func createGroup(memberName: String) async {
        let trimmed = memberName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            let c = try await client.createGroup(groupName: "Skivakantie van \(trimmed)", memberName: trimmed)
            await activate(creds: c)
        } catch {
            isLoading = false
            handleError(error)
        }
    }

    public func joinGroup(code: String, memberName: String) async {
        let trimmed = memberName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normCode = FamilyClient.normalizeCode(code)
        guard !trimmed.isEmpty, !normCode.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            let c = try await client.joinGroup(code: normCode, memberName: trimmed)
            await activate(creds: c)
        } catch {
            isLoading = false
            handleError(error)
        }
    }

    /// Verlaat de groep. Geeft `true` als de server het wissen bevestigde (2xx) en het lidmaatschap lokaal is opgeruimd.
    /// Zonder bevestiging blijven de gegevens op de iPhone staan, zodat de gebruiker het opnieuw kan proberen.
    @discardableResult
    public func leaveGroup() async -> Bool {
        guard let leaving = creds, !isLeaving else { return false }
        endPositionSession()
        isLeaving = true
        leaveErrorMessage = nil
        pollTask?.cancel()
        pollTask = nil
        do {
            try await client.leaveGroup(creds: leaving)
        } catch {
            isLeaving = false
            leaveErrorMessage = Self.leaveFailedMessage
            if creds == leaving, isSceneActive { startPolling() }
            return false
        }
        await clearLocalMembership()
        isLeaving = false
        return true
    }

    public static let leaveFailedMessage = "Verlaten lukte niet. Je naam en wat je deelde staan nog in de groep. Probeer het opnieuw als je bereik hebt."

    public static let removeFailedMessage = "Verwijderen lukte niet. Probeer het opnieuw als je bereik hebt."

    /// Haalt een ander lid (met al zijn bijdragen) uit de groep. Geeft `true` als het lid weg is.
    @discardableResult
    public func removeMember(id: String) async -> Bool {
        guard let creds, id != creds.memberId, !isLeaving else { return false }
        do {
            try await client.removeMember(creds: creds, id: id)
        } catch let err as FamilyError where err.status == 404 {
            // Al weg: gewoon verversen.
        } catch let err as FamilyError where err.status == 401 {
            handleError(err)
            return false
        } catch {
            errorMessage = Self.removeFailedMessage
            return false
        }
        errorMessage = nil
        await refresh()
        return true
    }

    /// E-mail aan support om ongewenst gedrag of ongewenste inhoud van een lid te melden.
    public func reportURL(for member: FamilyMember) -> URL? {
        var comps = URLComponents()
        comps.scheme = "mailto"
        comps.path = AppConstants.supportEmail
        let code = creds?.code ?? state?.group.code ?? "onbekend"
        comps.queryItems = [
            URLQueryItem(name: "subject", value: "Melding familiegroep Skikaart"),
            URLQueryItem(name: "body", value: "Groepscode: \(code)\nLid: \(member.name) (\(member.id))\n\nWat is er gebeurd?\n"),
        ]
        return comps.url
    }

    public func dismissLeaveError() {
        leaveErrorMessage = nil
    }

    enum GroupAction {
        case respond(String, Bool)
        case quick(FamilyQuickKind?)
        case block(String, Bool)
        case rotate
    }

    private(set) var updatingGroup = false
    var actionError: String?

    func perform(_ action: GroupAction) async {
        guard let creds, !isLeaving, !updatingGroup else { return }
        actionError = nil
        updatingGroup = true
        defer { updatingGroup = false }
        do {
            switch action {
            case let .respond(id, coming):
                try await client.respond(creds: creds, meetingId: id, coming: coming)
            case let .quick(kind):
                try await client.quick(creds: creds, kind: kind)
            case let .block(id, enabled):
                guard id != creds.memberId else { return }
                try await client.block(creds: creds, id: id, enabled: enabled)
                guard self.creds == creds, !isLeaving else { return }
                // Geen oude kaart of meldingen terugzetten wanneer het volgende ophalen mislukt.
                refreshID = UUID()
                membershipSession = UUID()
                storedState = nil
                state = nil
                lastRefresh = nil
                rebuildMapOverlay()
                await files.delete("family-state.json")
            case .rotate:
                try await client.rotateInvite(creds: creds)
            }
            guard self.creds == creds else { return }
            await refresh()
        } catch {
            guard self.creds == creds, !isLeaving else { return }
            if let e = error as? FamilyError, [401, 403, 404, 409].contains(e.status) {
                await refresh()
            }
            actionError = error.localizedDescription
        }
    }

    public func setShareLocation(_ enabled: Bool) {
        endPositionSession()
        shareLocation = enabled
        let memberId = creds?.memberId
        let previous = preferenceSave
        preferenceSave = Task { [files] in
            await previous?.value
            try? await files.writeJSON(FamilyPrefs(share: enabled, memberId: memberId), to: "family-prefs.json")
        }
    }

    @discardableResult
    public func setMeet(name: String, lon: Double, lat: Double, time: String, areaId: String?) async -> Bool {
        guard let creds else { return false }
        do {
            try await client.setMeet(creds: creds, name: name, lon: lon, lat: lat, time: time, area: areaId)
            await refresh()
            return true
        } catch {
            handleError(error)
            return false
        }
    }

    public func clearMeet() async {
        guard let creds else { return }
        do {
            try await client.clearMeet(creds: creds)
            await refresh()
        } catch {
            handleError(error)
        }
    }

    @discardableResult
    public func addPlan(label: String, kind: String, lon: Double, lat: Double, areaId: String?) async -> Bool {
        guard let creds else { return false }
        do {
            _ = try await client.addPlan(creds: creds, label: label, kind: kind, lon: lon, lat: lat, area: areaId)
            await refresh()
            return true
        } catch {
            handleError(error)
            return false
        }
    }

    public func togglePlan(id: String) async {
        guard let creds, var current = state, let idx = current.plan.firstIndex(where: { $0.id == id }) else { return }
        guard pendingPlanChanges.insert(id).inserted else { return }
        defer { pendingPlanChanges.remove(id) }
        let nextDone = !current.plan[idx].done
        current.plan[idx].done = nextDone
        state = current
        do {
            try await client.setPlanDone(creds: creds, id: id, done: nextDone)
            await refresh()
        } catch {
            guard self.creds == creds else { return }
            if let index = state?.plan.firstIndex(where: { $0.id == id }) {
                state?.plan[index].done = !nextDone
            }
            handleError(error)
        }
    }

    public func removePlan(id: String) async {
        guard let creds else { return }
        do {
            try await client.removePlan(creds: creds, id: id)
            await refresh()
        } catch {
            handleError(error)
        }
    }

    public func shareOnce(_ result: WhereAmIResult, areaId: String?) async -> Bool {
        guard let creds, !isLeaving else { return false }
        do {
            try await client.shareLocation(creds: creds, text: result.text, lon: result.lon, lat: result.lat, area: areaId)
            return true
        } catch {
            return false
        }
    }

    /// Wordt aangeroepen tijdens skidag-opname (ook op de achtergrond) om positie te delen en groepsmeldingen op te halen.
    public func handleTrackedPoint(_ point: TrackPoint) {
        guard let creds, !isLeaving else { return }
        let now = Date().timeIntervalSince1970 * 1000.0
        if shareLocation, sendTask == nil, positionRetry.ready(at: .now) {
            let moved: Double
            if let last = lastSentPos {
                moved = CLLocation(latitude: last.lat, longitude: last.lon)
                    .distance(from: CLLocation(latitude: point.lat, longitude: point.lon))
            } else {
                moved = .infinity
            }
            let elapsed = lastSentPos.map { now - $0.ts } ?? .infinity
            if lastSentPos == nil || elapsed > 60_000 || (moved > 40 && elapsed > 15_000) {
                let acc = point.acc.flatMap { (0...100_000).contains($0) ? Int($0.rounded()) : nil }
                let session = positionSession
                sendTask = Task { [weak self, client] in
                    guard !Task.isCancelled else { return }
                    do {
                        try await client.sendPosition(creds: creds, lon: point.lon, lat: point.lat, acc: acc)
                        guard let self, self.positionSession == session, self.creds == creds else { return }
                        self.positionRetry = PositionRetry()
                        self.lastSentPos = (now, point.lon, point.lat)
                        self.lastDelivery = Date()
                        self.deliveryFailed = false
                        self.sendTask = nil
                    } catch {
                        guard let self, self.positionSession == session else { return }
                        self.positionRetry.failed(at: .now)
                        self.deliveryFailed = true
                        self.sendTask = nil
                    }
                }
            }
        }

        // Buiten de app alleen controleren als de skiopname toch al een GPS-punt oplevert.
        if !isSceneActive, arrivalAlerts.meetingID != nil, Date().timeIntervalSince(lastArrivalCheck) >= 60 {
            lastArrivalCheck = Date()
            Task { [weak self] in await self?.refresh() }
        }

        if now - lastNotificationPoll > 90_000 {
            lastNotificationPoll = now
            let session = membershipSession
            Task { [weak self, client] in
                guard let events = try? await client.fetchNotifications(creds: creds) else { return }
                await MainActor.run { [weak self] in
                    guard self?.membershipSession == session else { return }
                    self?.deliverLocalNotifications(events)
                }
            }
        }
    }

    // MARK: - Interne hulpen

    private func activate(creds: FamilyCredentials) async {
        self.creds = creds
        self.pendingInviteCode = nil
        // Nieuw lidmaatschap: locatie delen staat uit tot de gebruiker het zelf aanzet.
        shareLocation = false
        endPositionSession()
        lastRefresh = nil
        try? await files.writeJSON(creds, to: "family.json")
        try? await files.writeJSON(FamilyPrefs(share: false, memberId: creds.memberId), to: "family-prefs.json")
        await refresh()
        startPolling()
    }

    private func startPolling() {
        pollTask?.cancel()
        guard isSceneActive else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.rebuildMapOverlay()
                await self?.refresh()
                let delay = self?.refreshFailed == true ? 60 : (ProcessInfo.processInfo.isLowPowerModeEnabled ? 40 : 20)
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func deliverLocalNotifications(_ events: [FamilyNotificationEvent]) {
        let fresh = events.filter { $0.id > lastNotifiedEventId }.suffix(3)
        for ev in fresh {
            lastNotifiedEventId = max(lastNotifiedEventId, ev.id)
            let content = UNMutableNotificationContent()
            content.title = "Skikaart"
            content.body = ev.text
            content.sound = .default
            let req = UNNotificationRequest(identifier: "skikaart-fam-\(ev.id)", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req)
        }
    }

    private func handleError(_ error: Error) {
        if let famErr = error as? FamilyError {
            if creds != nil, famErr.status == 401 || famErr.status == 404 {
                // De groep is met deze code niet meer bereikbaar: alleen lokaal opruimen, geen wisverzoek en geen wisbevestiging.
                Task { await clearLocalMembership() }
                errorMessage = "Je bent niet (meer) lid van deze groep, of de groep bestaat niet meer."
                return
            }
            errorMessage = famErr.message
        } else {
            errorMessage = "Er ging iets mis met de familiegroep."
        }
    }

    /// Ruimt het lidmaatschap op deze iPhone op (bestanden, status, kaart). Verstuurt niets.
    private func clearLocalMembership() async {
        pollTask?.cancel()
        pollTask = nil
        creds = nil
        actionError = nil
        storedState = nil
        state = nil
        shareLocation = false
        endPositionSession()
        lastRefresh = nil
        leaveErrorMessage = nil
        rebuildMapOverlay()
        await files.delete("family.json")
        await files.delete("family-state.json")
        await files.delete("family-prefs.json")
    }

    private func rebuildMapOverlay() {
        guard let st = state else {
            familyGeoJSON = MapSourcesSnapshot.emptyGeoJSON
            activeMapMemberCount = 0
            return
        }
        let now = Date().timeIntervalSince1970 * 1000.0
        var features: [[String: Any]] = []
        var activeCount = 0

        for m in st.members where m.id != st.you {
            guard let pos = Self.visiblePosition(m.pos) else { continue }
            let stale = (now - pos.ts) >= 3 * 60_000
            if !stale { activeCount += 1 }
            let age = FamilyClient.ago(tsMs: pos.ts, nowMs: now)
            let label = stale ? "\(m.name) · oud · \(age)" : "\(m.name) · \(age)"
            features.append([
                "type": "Feature",
                "geometry": ["type": "Point", "coordinates": [pos.lon, pos.lat]],
                "properties": ["name": label, "color": m.color, "stale": stale],
            ])
        }
        if let meet = st.meet, meet.isToday {
            features.append([
                "type": "Feature",
                "geometry": ["type": "Point", "coordinates": [meet.lon, meet.lat]],
                "properties": ["meet": true, "name": "\(meet.time) \(meet.name)"],
            ])
        }

        let fc: [String: Any] = ["type": "FeatureCollection", "features": features]
        if let data = try? JSONSerialization.data(withJSONObject: fc),
           let str = String(data: data, encoding: .utf8) {
            familyGeoJSON = str
        } else {
            familyGeoJSON = MapSourcesSnapshot.emptyGeoJSON
        }
        activeMapMemberCount = activeCount
    }
}

// Geen wachtrij van posities. Na herstel wordt alleen het nieuwste GPS-punt aangeboden.
struct PositionRetry {
    private var seconds = 5
    private var next: ContinuousClock.Instant?

    func ready(at now: ContinuousClock.Instant) -> Bool {
        next.map { now >= $0 } ?? true
    }

    mutating func failed(at now: ContinuousClock.Instant) {
        next = now.advanced(by: .seconds(seconds))
        seconds = min(60, seconds * 2)
    }
}

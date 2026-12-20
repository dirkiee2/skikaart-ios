import Foundation
import Testing
@testable import Skikaart

// MARK: - Nep-familieserver

/// Antwoorden per route: methode + actie na de groepscode ("POST leave", "GET state", "POST members", "POST create").
final class FamilyStubRegistry: @unchecked Sendable {
    enum Reply {
        case json(Int, String, delay: Double = 0)
        case failure(URLError.Code)
    }

    static let shared = FamilyStubRegistry()
    private let lock = NSLock()
    private var replies: [String: Reply] = [:]
    private var counts: [String: Int] = [:]

    func reset(_ replies: [String: Reply]) {
        lock.withLock {
            self.replies = replies
            counts = [:]
        }
    }

    func reply(for key: String) -> Reply? {
        lock.withLock {
            counts[key, default: 0] += 1
            return replies[key]
        }
    }

    func count(_ key: String) -> Int {
        lock.withLock { counts[key, default: 0] }
    }
}

final class FamilyStubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func routeKey(_ request: URLRequest) -> String {
        let parts = request.url?.pathComponents ?? []
        let action: String
        if let idx = parts.firstIndex(of: "groups"), parts.count > idx + 2 {
            action = parts[(idx + 2)...].joined(separator: "/")
        } else {
            action = "create"
        }
        return "\(request.httpMethod ?? "GET") \(action)"
    }

    override func startLoading() {
        let key = Self.routeKey(request)
        let reply = FamilyStubRegistry.shared.reply(for: key) ?? .json(404, #"{"error":"Onbekende actie"}"#)
        switch reply {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .json(let status, let body, let delay):
            let deliver = { [self] in
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["content-type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            if delay > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: deliver)
            } else {
                deliver()
            }
        }
    }

    override func stopLoading() {}
}

// MARK: - Tests

@Suite("Groep verlaten en locatie delen", .serialized)
@MainActor
struct FamilyLeaveTests {
    static let stateJSON = #"""
    {"group":{"code":"ABC-DEF","name":"Testgroep"},"you":"m1",
     "members":[{"id":"m1","name":"Anna","color":"#e4572e","hasPush":false}],
     "meet":null,"plan":[]}
    """#
    static let joinJSON = ##"{"code":"ABC-DEF","member":{"id":"m2","name":"Bram","color":"#7b2cbf"},"token":"tok2"}"##

    let root: URL
    let files: FileStore
    let client: FamilyClient

    init() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("family-tests-\(UUID().uuidString)", isDirectory: true)
        files = FileStore(rootURL: root)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FamilyStubURLProtocol.self]
        client = FamilyClient(session: URLSession(configuration: config), baseURL: URL(string: "https://stub.invalid/api/groups")!)
    }

    /// Een model met een bestaand lidmaatschap (Anna, m1) en een gecachte groepsstatus.
    private func memberModel(_ replies: [String: FamilyStubRegistry.Reply]) async throws -> FamilyModel {
        var all: [String: FamilyStubRegistry.Reply] = ["GET state": .json(200, Self.stateJSON)]
        all.merge(replies) { _, new in new }
        FamilyStubRegistry.shared.reset(all)
        try await files.writeJSON(FamilyCredentials(code: "ABC-DEF", memberId: "m1", token: "tok1", name: "Anna"), to: "family.json")
        try await files.writeData(Data(Self.stateJSON.utf8), to: "family-state.json")
        let model = FamilyModel(files: files, client: client)
        await model.loadInitialState()
        model.setSceneActive(false) // geen achtergrondpeiling tijdens de test
        #expect(model.creds != nil)
        return model
    }

    private func expectMembershipKept(_ model: FamilyModel) async {
        #expect(model.creds?.memberId == "m1")
        #expect(model.leaveErrorMessage == FamilyModel.leaveFailedMessage)
        #expect(await files.exists("family.json"))
        #expect(await files.exists("family-state.json"))
    }

    private func expectMembershipCleared(_ model: FamilyModel) async {
        #expect(model.creds == nil)
        #expect(model.state == nil)
        #expect(model.familyGeoJSON == MapSourcesSnapshot.emptyGeoJSON)
        #expect(await files.exists("family.json") == false)
        #expect(await files.exists("family-state.json") == false)
        // Ook na herladen is er geen lidmaatschap meer.
        let reloaded = FamilyModel(files: files, client: client)
        await reloaded.loadInitialState()
        #expect(reloaded.creds == nil)
        reloaded.setSceneActive(false)
    }

    @Test("Zonder bereik blijft het lidmaatschap bewaard en volgt een melding")
    func leaveKeepsCredentialsWhenServerUnreachable() async throws {
        let model = try await memberModel(["POST leave": .failure(.notConnectedToInternet)])
        #expect(await model.leaveGroup() == false)
        await expectMembershipKept(model)
    }

    @Test("Een algemene 401, 404 of 500 op verlaten geldt niet als wisbevestiging", arguments: [401, 404, 500])
    func leaveKeepsCredentialsOnUnconfirmedStatus(status: Int) async throws {
        let model = try await memberModel(["POST leave": .json(status, #"{"error":"Niet (meer) lid van deze groep"}"#)])
        #expect(await model.leaveGroup() == false)
        await expectMembershipKept(model)
        model.dismissLeaveError()
        #expect(model.leaveErrorMessage == nil)
    }

    @Test("Bevestigd vertrek ruimt alles op deze iPhone op")
    func leaveClearsLocallyOnSuccess() async throws {
        let model = try await memberModel(["POST leave": .json(200, #"{"ok":true,"removed":true}"#)])
        #expect(await model.leaveGroup() == true)
        await expectMembershipCleared(model)
    }

    @Test("Bevestiging dat het lid al eerder is gewist, ruimt ook op")
    func leaveClearsLocallyWhenServerConfirmsPriorDeletion() async throws {
        let model = try await memberModel(["POST leave": .json(200, #"{"ok":true,"alreadyLeft":true}"#)])
        #expect(await model.leaveGroup() == true)
        await expectMembershipCleared(model)
    }

    @Test("Late peiling herstelt de groep niet en een dubbele tik geeft één verzoek")
    func leaveIgnoresLateRefreshAndDuplicateTap() async throws {
        let model = try await memberModel([
            "GET state": .json(200, Self.stateJSON, delay: 0.6),
            "POST leave": .json(200, #"{"ok":true,"removed":true}"#, delay: 0.2),
        ])
        let lateRefresh = Task { await model.refresh() }
        try await Task.sleep(for: .milliseconds(50))
        async let first = model.leaveGroup()
        async let second = model.leaveGroup()
        let results = await [first, second]
        await lateRefresh.value
        #expect(results.filter { $0 }.count == 1)
        #expect(FamilyStubRegistry.shared.count("POST leave") == 1)
        await expectMembershipCleared(model)
    }

    @Test("Een 401 tijdens peilen ruimt alleen lokaal op, zonder wisverzoek")
    func unauthorizedRefreshClearsLocallyWithoutLeaveRequest() async throws {
        let model = try await memberModel(["GET state": .json(401, #"{"error":"Niet (meer) lid van deze groep"}"#)])
        await model.refresh()
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.creds == nil)
        #expect(model.errorMessage != nil)
        #expect(FamilyStubRegistry.shared.count("POST leave") == 0)
    }

    @Test("Nieuw lidmaatschap deelt pas een positie na opt-in, en de keuze hoort bij dat lidmaatschap")
    func newMembershipSharesOnlyAfterOptIn() async throws {
        FamilyStubRegistry.shared.reset([
            "POST members": .json(201, Self.joinJSON),
            "GET state": .json(200, Self.stateJSON),
            "POST position": .json(200, #"{"ok":true}"#),
        ])
        // Oude voorkeur van vóór 2.6.0 (zonder lidmaatschap) mag niet meetellen.
        try await files.writeData(Data(#"{"share":true}"#.utf8), to: "family-prefs.json")

        let model = FamilyModel(files: files, client: client)
        await model.loadInitialState()
        #expect(model.shareLocation == false)
        await model.joinGroup(code: "ABC-DEF", memberName: "Bram")
        model.setSceneActive(false)
        #expect(model.creds?.memberId == "m2")
        #expect(model.shareLocation == false)

        let point = TrackPoint(t: 0, lon: 10.29, lat: 46.97, alt: 2300, speed: 5, acc: 8)
        model.handleTrackedPoint(point)
        await model.sendTask?.value
        #expect(FamilyStubRegistry.shared.count("POST position") == 0)

        model.setShareLocation(true)
        model.handleTrackedPoint(point)
        await model.sendTask?.value
        #expect(FamilyStubRegistry.shared.count("POST position") == 1)

        await model.preferenceSave?.value
        // Na een herstart blijft de bewuste keuze voor dit lidmaatschap gelden.
        let restarted = FamilyModel(files: files, client: client)
        await restarted.loadInitialState()
        restarted.setSceneActive(false)
        #expect(restarted.shareLocation == true)

        // Uitzetten wordt ook onthouden.
        restarted.setShareLocation(false)
        await restarted.preferenceSave?.value
        let again = FamilyModel(files: files, client: client)
        await again.loadInitialState()
        again.setSceneActive(false)
        #expect(again.shareLocation == false)
    }

    @Test("Opnieuw lid worden begint weer met delen uit")
    func rejoinStartsWithSharingOff() async throws {
        let model = try await memberModel([
            "POST leave": .json(200, #"{"ok":true,"removed":true}"#),
            "POST members": .json(201, Self.joinJSON),
        ])
        model.setShareLocation(true)
        #expect(await model.leaveGroup() == true)
        #expect(model.shareLocation == false)
        await model.joinGroup(code: "ABC-DEF", memberName: "Bram")
        model.setSceneActive(false)
        #expect(model.creds?.memberId == "m2")
        #expect(model.shareLocation == false)
    }

    // MARK: - Melden en lid verwijderen (richtlijn 1.2)

    @Test("Lid verwijderen stuurt één verzoek en ververst de groep")
    func removeMemberCallsServer() async throws {
        let model = try await memberModel(["DELETE members/m9": .json(200, #"{"ok":true}"#)])
        #expect(await model.removeMember(id: "m9") == true)
        #expect(FamilyStubRegistry.shared.count("DELETE members/m9") == 1)
        #expect(model.creds?.memberId == "m1")
    }

    @Test("Een lid dat al weg is (404) geldt als verwijderd")
    func removeMemberAlreadyGone() async throws {
        let model = try await memberModel(["DELETE members/m9": .json(404, #"{"error":"Lid niet gevonden"}"#)])
        #expect(await model.removeMember(id: "m9") == true)
        #expect(model.errorMessage == nil)
    }

    @Test("Jezelf verwijderen kan niet via deze weg")
    func removeSelfIsRefused() async throws {
        let model = try await memberModel([:])
        #expect(await model.removeMember(id: "m1") == false)
        #expect(FamilyStubRegistry.shared.count("DELETE members/m1") == 0)
    }

    @Test("Zonder bereik blijft het lid staan en volgt een melding")
    func removeMemberFailsOffline() async throws {
        let model = try await memberModel(["DELETE members/m9": .failure(.notConnectedToInternet)])
        #expect(await model.removeMember(id: "m9") == false)
        #expect(model.errorMessage == FamilyModel.removeFailedMessage)
        #expect(model.creds?.memberId == "m1")
    }

    @Test("Melden opent een e-mail aan support met groepscode en lid")
    func reportURLContainsContext() async throws {
        let model = try await memberModel([:])
        let member = FamilyMember(id: "m9", name: "Kees", color: "#000000", pos: nil, hasPush: nil)
        let url = try #require(model.reportURL(for: member))
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(comps.scheme == "mailto")
        #expect(comps.path == AppConstants.supportEmail)
        let body = comps.queryItems?.first { $0.name == "body" }?.value ?? ""
        #expect(body.contains("ABC-DEF"))
        #expect(body.contains("Kees"))
        #expect(body.contains("m9"))
    }
}

extension FamilyLeaveTests {
    @Test func explicitPositionDoesNotEnableLiveSharing() async throws {
        let model = try await memberModel(["POST share": .json(200, "{}")])
        #expect(!model.shareLocation)
        #expect(FamilyStubRegistry.shared.count("POST share") == 0)
        let result = WhereAmIResult(text: "Hier", shareURL: "", lon: 12, lat: 47)
        #expect(await model.shareOnce(result, areaId: nil))
        #expect(FamilyStubRegistry.shared.count("POST share") == 1)
        #expect(!model.shareLocation)
    }
}

extension FamilyLeaveTests {
    @Test func positionExpiresLocallyWithoutServer() {
        let start = Date(timeIntervalSince1970: 100000)
        let position = FamilyPosition(lon: 12, lat: 47, acc: 10, ts: start.timeIntervalSince1970 * 1000)
        #expect(FamilyModel.visiblePosition(position, now: start) == position)
        #expect(FamilyModel.visiblePosition(position, now: start.addingTimeInterval(43200)) == nil)
    }

    @Test func failedPositionIsNotMarkedAsDelivered() async throws {
        let model = try await memberModel(["POST position": .failure(.notConnectedToInternet)])
        model.setShareLocation(true)
        let point = TrackPoint(t: Date().timeIntervalSince1970 * 1000, lon: 12, lat: 47, alt: nil, speed: nil, acc: 8)
        model.handleTrackedPoint(point)
        await model.sendTask?.value
        #expect(model.deliveryFailed)
        #expect(model.lastDelivery == nil)
        model.setShareLocation(false)
        #expect(!model.deliveryFailed)
    }
}

extension FamilyLeaveTests {
    @Test func invitationAndMeetingResponse() async throws {
        let json = ##"""
        {"group":{"code":"ABC-DEF","name":"Testgroep"},"you":"m1","adminId":"m1","invitation":"ABC-DEF-234-567",
         "members":[{"id":"m1","name":"Anna","color":"#e4572e","quick":{"kind":"lift","ts":100000}}],
         "meet":{"meetingId":"lunch","coming":["m1"],"name":"Hut","lon":12,"lat":47,"time":"12:30","ts":100000,"by":"m1"},"plan":[]}
        """##
        let state = try JSONDecoder().decode(FamilyState.self, from: Data(json.utf8))
        #expect(state.isAdmin)
        #expect(state.inviteCode == FamilyClient.normalizeCode("abcdef 234567"))
        #expect(state.meet?.coming == ["m1"])
        let message = try #require(state.members.first?.quick)
        #expect(message.visible(at: Date(timeIntervalSince1970: 101)) == .lift)
        #expect(message.visible(at: Date(timeIntervalSince1970: 1900)) == nil)
        let model = try await memberModel(["GET state": .json(200, json), "POST invitation": .json(200, "{}")])
        await model.perform(.rotate)
        #expect(model.inviteShareText?.contains("ABC-DEF-234-567") == true)
        #expect(FamilyStubRegistry.shared.count("POST invitation") == 1)
    }

    @Test func quickWithoutSharingOrPosition() async throws {
        let model = try await memberModel(["PUT quick": .json(200, "{}"), "PUT respond": .json(409, #"{"error":"Gewijzigd"}"#)])
        await model.perform(.quick(.lunch))
        await model.perform(.quick(nil))
        #expect(FamilyStubRegistry.shared.count("PUT quick") == 2)
        #expect(FamilyStubRegistry.shared.count("POST position") == 0)
        #expect(FamilyStubRegistry.shared.count("POST share") == 0)
        #expect(!model.shareLocation)
        await model.perform(.respond("oud", true))
        #expect(model.actionError == "Gewijzigd")
        #expect(model.creds != nil)
    }
}

extension FamilyLeaveTests {
    @Test func refreshFailureIsVisibleUntilServerRecovers() async throws {
        let model = try await memberModel(["GET state": .failure(.notConnectedToInternet)])
        await model.refresh()
        #expect(model.refreshFailed)
        #expect(model.errorMessage != nil)
        #expect(model.state?.you == "m1")
        #expect(model.lastRefresh == nil)
        FamilyStubRegistry.shared.reset(["GET state": .json(200, Self.stateJSON)])
        await model.refresh()
        #expect(!model.refreshFailed)
        #expect(model.errorMessage == nil)
        #expect(model.lastRefresh != nil)
        #expect(!model.shareLocation)
    }
}

extension FamilyLeaveTests {
    @Test func blockInvalidatesOldStateWhenRefreshFails() async throws {
        let model = try await memberModel(["PUT block/m2": .json(200, "{}"), "GET state": .failure(.notConnectedToInternet)])
        let before = model.membershipSession
        await model.perform(.block("m2", true))
        #expect(FamilyStubRegistry.shared.count("PUT block/m2") == 1)
        #expect(model.membershipSession != before)
        #expect(model.state == nil)
        #expect(model.refreshFailed)
        #expect(model.creds != nil)
    }

    @Test func offlineBlockIsNotConfirmed() async throws {
        let model = try await memberModel(["PUT block/m2": .failure(.notConnectedToInternet)])
        await model.perform(.block("m2", true))
        #expect(model.actionError != nil)
        #expect(model.state?.you == "m1")
        #expect(!model.shareLocation)
    }
}

extension FamilyLeaveTests {
    @Test func noPositionStormWithoutSignal() async throws {
        let model = try await memberModel(["POST position": .failure(.notConnectedToInternet)])
        model.setShareLocation(true)
        let point = TrackPoint(t: Date().timeIntervalSince1970 * 1000, lon: 12, lat: 47, alt: nil, speed: nil, acc: 8)
        for _ in 0..<50 {
            model.handleTrackedPoint(point)
            await model.sendTask?.value
        }
        #expect(FamilyStubRegistry.shared.count("POST position") == 1)
        #expect(model.deliveryFailed)
        model.setShareLocation(false)
    }

    @Test func retryDelayHasCeiling() {
        var policy = PositionRetry()
        var now = ContinuousClock.now
        for seconds in [5, 10, 20, 40, 60, 60] {
            #expect(policy.ready(at: now))
            policy.failed(at: now)
            now = now.advanced(by: .seconds(seconds))
            #expect(!policy.ready(at: now.advanced(by: .milliseconds(-1))))
            #expect(policy.ready(at: now))
        }
    }
}

extension FamilyLeaveTests {
    @Test func previousMembershipCacheStaysHidden() async throws {
        _ = try await memberModel([:])
        try await files.writeJSON(FamilyCredentials(code: "ABC-DEF", memberId: "m2", token: "tok2", name: "Bram"), to: "family.json")
        let next = FamilyModel(files: files, client: client)
        next.setSceneActive(false)
        await next.loadInitialState()
        #expect(next.state == nil)
        #expect(next.creds?.memberId == "m2")
    }
}

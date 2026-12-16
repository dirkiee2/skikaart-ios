import Foundation

public struct FamilyCredentials: Codable, Sendable, Equatable {
    public let code: String
    public let memberId: String
    public let token: String
    public let name: String
}

public struct FamilyPosition: Codable, Sendable, Equatable {
    public let lon: Double
    public let lat: Double
    public let acc: Double?
    public let ts: Double
}

public enum FamilyQuickKind: String, Sendable, CaseIterable {
    case lift, wait, lunch

    public var title: String {
        switch self {
        case .lift: "Boven aan de lift"
        case .wait: "Even wachten"
        case .lunch: "Tijd voor lunch"
        }
    }

    var symbol: String {
        switch self {
        case .lift: "mountain.2.fill"
        case .wait: "hand.raised.fill"
        case .lunch: "fork.knife"
        }
    }
}

public struct FamilyQuick: Codable, Sendable, Equatable {
    let kind: String
    let ts: Double

    func visible(at now: Date) -> FamilyQuickKind? {
        let age = now.timeIntervalSince1970 - ts / 1000
        guard age >= -60, age < 1800 else { return nil }
        return FamilyQuickKind(rawValue: kind)
    }
}

public struct FamilyMember: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let color: String
    public let pos: FamilyPosition?
    public let hasPush: Bool?
    public var quick: FamilyQuick? = nil
}

public struct FamilyMeet: Codable, Sendable, Equatable {
    public var meetingId: String? = nil
    public var coming: [String]? = nil
    public var createdAt: Date { Date(timeIntervalSince1970: ts / 1000) }
    public var isToday: Bool { Calendar.current.isDateInToday(createdAt) }

    public let name: String
    public let lon: Double
    public let lat: Double
    public let time: String
    public let area: String?
    public let by: String
    public let ts: Double
}

public struct FamilyPlanItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let kind: String
    public let lon: Double
    public let lat: Double
    public let area: String?
    public var done: Bool
    public let by: String
    public let ts: Double
}

public struct FamilyGroupInfo: Codable, Sendable, Equatable {
    public let code: String
    public let name: String
}

public struct FamilyState: Codable, Sendable, Equatable {
    public let group: FamilyGroupInfo
    public let you: String
    public let members: [FamilyMember]
    public let meet: FamilyMeet?
    public var plan: [FamilyPlanItem]
    public var adminId: String? = nil
    public var invitation: String? = nil
    public var isAdmin: Bool { adminId == you }
    public var inviteCode: String { invitation ?? group.code }
}

public struct FamilyPrefs: Codable, Sendable, Equatable {
    public let share: Bool
    /// Het lidmaatschap waarvoor deze keuze geldt. Ontbreekt bij voorkeuren van vóór versie 2.6.0.
    public let memberId: String?

    public init(share: Bool, memberId: String?) {
        self.share = share
        self.memberId = memberId
    }
}

public struct FamilyNotificationEvent: Codable, Sendable, Equatable {
    public let id: Int
    public let text: String
}

public struct FamilyError: Error, Sendable, LocalizedError {
    public let status: Int
    public let message: String

    public var errorDescription: String? { message }
}

private struct JoinResponse: Decodable {
    struct Member: Decodable {
        let id: String
        let name: String
        let color: String
    }
    let code: String
    let member: Member
    let token: String
}

private struct ErrorEnvelope: Decodable {
    let error: String?
}

private struct NotificationsResponse: Decodable {
    let events: [FamilyNotificationEvent]
}

/// REST-client voor de familieserver (`/api/groups/...`), 100% compatibel met de web-app en React Native-app.
public actor FamilyClient {
    private let session: URLSession
    private let baseURL: URL

    public init(session: URLSession = .shared, baseURL: URL = AppConstants.webBase.appendingPathComponent("api/groups")) {
        self.session = session
        self.baseURL = baseURL
    }

    public func createGroup(groupName: String, memberName: String) async throws -> FamilyCredentials {
        struct Body: Encodable { let groupName: String; let memberName: String }
        let res: JoinResponse = try await request(path: "", method: "POST", body: Body(groupName: groupName, memberName: memberName))
        return FamilyCredentials(code: res.code, memberId: res.member.id, token: res.token, name: res.member.name)
    }

    public func joinGroup(code: String, memberName: String) async throws -> FamilyCredentials {
        struct Body: Encodable { let memberName: String; let invitation: String }
        let invitation = Self.normalizeCode(code)
        guard invitation.range(of: #"^[A-Z0-9]{3}(?:-[A-Z0-9]{3}){1,3}$"#, options: .regularExpression) != nil,
              invitation.count == 7 || invitation.count == 15 else {
            throw FamilyError(status: 400, message: "Vul de volledige code in of scan de QR-code.")
        }
        let res: JoinResponse = try await request(path: "/\(invitation.prefix(7))/members", method: "POST",
                                                   body: Body(memberName: memberName, invitation: invitation))
        return FamilyCredentials(code: res.code, memberId: res.member.id, token: res.token, name: res.member.name)
    }

    func rotateInvite(creds: FamilyCredentials) async throws {
        try await requestVoid(path: "/\(creds.code)/invitation", method: "POST", auth: creds)
    }

    func respond(creds: FamilyCredentials, meetingId: String, coming: Bool) async throws {
        struct Body: Encodable { let meetingId: String; let coming: Bool }
        try await requestVoid(path: "/\(creds.code)/respond", method: "PUT",
                              body: Body(meetingId: meetingId, coming: coming), auth: creds)
    }

    func quick(creds: FamilyCredentials, kind: FamilyQuickKind?) async throws {
        let body: [String: String?] = ["kind": kind?.rawValue]
        try await requestVoid(path: "/\(creds.code)/quick", method: "PUT", body: body, auth: creds)
    }

    public func getState(creds: FamilyCredentials) async throws -> FamilyState {
        try await request(path: "/\(creds.code)/state", method: "GET", auth: creds)
    }

    public func sendPosition(creds: FamilyCredentials, lon: Double, lat: Double, acc: Int?) async throws {
        struct Body: Encodable { let lon: Double; let lat: Double; let acc: Int? }
        try await requestVoid(path: "/\(creds.code)/position", method: "POST", body: Body(lon: lon, lat: lat, acc: acc), auth: creds)
    }

    public func setMeet(creds: FamilyCredentials, name: String, lon: Double, lat: Double, time: String, area: String?) async throws {
        struct Body: Encodable { let name: String; let lon: Double; let lat: Double; let time: String; let area: String? }
        try await requestVoid(path: "/\(creds.code)/meet", method: "PUT", body: Body(name: name, lon: lon, lat: lat, time: time, area: area), auth: creds)
    }

    public func clearMeet(creds: FamilyCredentials) async throws {
        try await requestVoid(path: "/\(creds.code)/meet", method: "DELETE", auth: creds)
    }

    public func shareLocation(creds: FamilyCredentials, text: String, lon: Double, lat: Double, area: String?) async throws {
        struct Body: Encodable { let text: String; let lon: Double; let lat: Double; let area: String? }
        try await requestVoid(path: "/\(creds.code)/share", method: "POST", body: Body(text: text, lon: lon, lat: lat, area: area), auth: creds)
    }

    public func addPlan(creds: FamilyCredentials, label: String, kind: String, lon: Double, lat: Double, area: String?) async throws -> FamilyPlanItem {
        struct Body: Encodable { let label: String; let kind: String; let lon: Double; let lat: Double; let area: String? }
        return try await request(path: "/\(creds.code)/plan", method: "POST", body: Body(label: label, kind: kind, lon: lon, lat: lat, area: area), auth: creds)
    }

    public func setPlanDone(creds: FamilyCredentials, id: String, done: Bool) async throws {
        struct Body: Encodable { let done: Bool }
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await requestVoid(path: "/\(creds.code)/plan/\(encoded)", method: "PATCH", body: Body(done: done), auth: creds)
    }

    public func removePlan(creds: FamilyCredentials, id: String) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await requestVoid(path: "/\(creds.code)/plan/\(encoded)", method: "DELETE", auth: creds)
    }

    public func removeMember(creds: FamilyCredentials, id: String) async throws {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        try await requestVoid(path: "/\(creds.code)/members/\(encoded)", method: "DELETE", auth: creds)
    }

    public func leaveGroup(creds: FamilyCredentials) async throws {
        try await requestVoid(path: "/\(creds.code)/leave", method: "POST", auth: creds)
    }

    public func fetchNotifications(creds: FamilyCredentials) async throws -> [FamilyNotificationEvent] {
        let res: NotificationsResponse = try await request(path: "/\(creds.code)/notifications", method: "GET", auth: creds)
        return res.events
    }

    // MARK: - Hulpfuncties

    public static func normalizeCode(_ input: String) -> String {
        let cleaned = input.uppercased().filter { $0.isLetter || $0.isNumber }
        if cleaned.count == 12 {
            return normalizeCode(String(cleaned.prefix(6))) + "-" + normalizeCode(String(cleaned.suffix(6)))
        }
        if cleaned.count == 6 {
            return "\(cleaned.prefix(3))-\(cleaned.suffix(3))"
        }
        return input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public static func ago(tsMs: Double, nowMs: Double = Date().timeIntervalSince1970 * 1000.0) -> String {
        let min = Int(((nowMs - tsMs) / 60_000.0).rounded())
        if min < 1 { return "net" }
        if min < 60 { return "\(min) min geleden" }
        let h = Int((Double(min) / 60.0).rounded())
        return h == 1 ? "1 uur geleden" : "\(h) uur geleden"
    }

    // MARK: - HTTP-uitvoering

    private func buildRequest(path: String, method: String, bodyData: Data?, auth: FamilyCredentials?) throws -> URLRequest {
        let fullStr = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path
        guard let url = URL(string: fullStr) else {
            throw FamilyError(status: 0, message: "Ongeldig serveradres.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 10
        if let bodyData {
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        if let auth {
            req.setValue("Bearer \(auth.memberId).\(auth.token)", forHTTPHeaderField: "authorization")
        }
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw FamilyError(status: 0, message: "De familieserver is niet bereikbaar. Heb je internet?")
        }
        guard let http = response as? HTTPURLResponse else {
            throw FamilyError(status: 0, message: "Onbekend antwoord van de familieserver.")
        }
        if !(200...299).contains(http.statusCode) {
            let errMsg = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data).error) ?? "Fout \(http.statusCode)"
            throw FamilyError(status: http.statusCode, message: errMsg)
        }
        return data
    }

    private func request<T: Decodable>(path: String, method: String, auth: FamilyCredentials? = nil) async throws -> T {
        let req = try buildRequest(path: path, method: method, bodyData: nil, auth: auth)
        let data = try await send(req)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func request<T: Decodable, B: Encodable>(path: String, method: String, body: B, auth: FamilyCredentials? = nil) async throws -> T {
        let dataBody = try JSONEncoder().encode(body)
        let req = try buildRequest(path: path, method: method, bodyData: dataBody, auth: auth)
        let data = try await send(req)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func requestVoid(path: String, method: String, auth: FamilyCredentials? = nil) async throws {
        let req = try buildRequest(path: path, method: method, bodyData: nil, auth: auth)
        _ = try await send(req)
    }

    private func requestVoid<B: Encodable>(path: String, method: String, body: B, auth: FamilyCredentials? = nil) async throws {
        let dataBody = try JSONEncoder().encode(body)
        let req = try buildRequest(path: path, method: method, bodyData: dataBody, auth: auth)
        _ = try await send(req)
    }
}

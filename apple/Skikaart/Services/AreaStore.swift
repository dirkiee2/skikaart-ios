import Foundation

public struct LoadedIndex: Sendable {
    public let areas: [SkiArea]
    public let areasJSON: String
    public let fromCache: Bool
}

public struct LoadedAreaJSON: Sendable {
    public let dataJSON: String
    public let fromCache: Bool
}

private struct SkiAreaIndexEnvelope: Decodable {
    let areas: [SkiArea]
}

/// Laadt de skigebiedenindex en losse gebiedsbestanden van `AppConstants.webBase` met lokale cache.
public actor AreaStore {
    private let files: FileStore
    private let session: URLSession
    private var cachedShapes: [String: String]?

    public init(files: FileStore = .shared, session: URLSession = .shared) {
        self.files = files
        self.session = session
    }

    public func loadIndex() async throws -> LoadedIndex {
        let path = "ski-areas.json"
        if let cached = await files.readData(path),
           let parsed = parseIndex(data: cached) {
            // Achtergrondverversing zonder de start te vertragen.
            Task { [weak self] in
                await self?.refreshIndexSilently()
            }
            return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: false)
        }
        let data = try await fetchData(AppConstants.webBase.appendingPathComponent("data/ski-areas.json"))
        try? await files.writeData(data, to: path)
        guard let parsed = parseIndex(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: false)
    }

    public func loadAreaData(areaId: String, preferCache: Bool = false) async throws -> LoadedAreaJSON {
        let path = "areas/\(areaId).json"
        if preferCache, let cached = await files.readString(path) {
            return LoadedAreaJSON(dataJSON: cached, fromCache: true)
        }
        let url = AppConstants.webBase.appendingPathComponent("data/areas/\(areaId).json")
        do {
            let data = try await fetchData(url)
            if let text = String(data: data, encoding: .utf8) {
                try? await files.writeData(data, to: path)
                return LoadedAreaJSON(dataJSON: text, fromCache: false)
            }
        } catch {
            if let cached = await files.readString(path) {
                return LoadedAreaJSON(dataJSON: cached, fromCache: true)
            }
            throw error
        }
        throw URLError(.cannotDecodeContentData)
    }

    public func loadAreaShapeJSON(areaId: String) async -> String? {
        if let cachedShapes {
            return cachedShapes[areaId]
        }
        let path = "ski-area-shapes.json"
        var rawData = await files.readData(path)
        if rawData == nil {
            if let fetched = try? await fetchData(AppConstants.webBase.appendingPathComponent("data/ski-area-shapes.json")) {
                try? await files.writeData(fetched, to: path)
                rawData = fetched
            }
        }
        guard let rawData,
              let dict = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            return nil
        }
        var map: [String: String] = [:]
        for (key, value) in dict {
            if let encoded = try? JSONSerialization.data(withJSONObject: value),
               let str = String(data: encoded, encoding: .utf8) {
                map[key] = str
            }
        }
        cachedShapes = map
        return map[areaId]
    }

    private func refreshIndexSilently() async {
        guard let data = try? await fetchData(AppConstants.webBase.appendingPathComponent("data/ski-areas.json")),
              parseIndex(data: data) != nil else { return }
        try? await files.writeData(data, to: "ski-areas.json")
    }

    private func fetchData(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func parseIndex(data: Data) -> (areas: [SkiArea], areasJSON: String)? {
        guard let envelope = try? JSONDecoder().decode(SkiAreaIndexEnvelope.self, from: data),
              let encodedAreas = try? JSONEncoder().encode(envelope.areas),
              let areasJSON = String(data: encodedAreas, encoding: .utf8) else {
            return nil
        }
        return (envelope.areas, areasJSON)
    }
}

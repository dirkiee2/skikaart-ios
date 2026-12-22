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
        if let cached = await files.readData(path), let parsed = parseIndex(data: cached) {
            let modified = await files.modificationDate(path)
            if let modified, (0..<21_600).contains(-modified.timeIntervalSinceNow) {
                return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: true)
            }
            Task { [weak self] in await self?.refreshIndexSilently() }
            return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: true)
        }
        // Ook bij een trage verbinding direct zoeken. De nieuwe index geldt vanaf de volgende start.
        if let data = bundled("index"), let parsed = parseIndex(data: data) {
            Task { [weak self] in await self?.refreshIndexSilently() }
            return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: true)
        }
        let data = try await fetchData(AppConstants.webBase.appendingPathComponent("data/ski-areas.json"))
        guard let parsed = parseIndex(data: data) else { throw URLError(.cannotDecodeContentData) }
        try? await files.writeData(data, to: path)
        return LoadedIndex(areas: parsed.areas, areasJSON: parsed.areasJSON, fromCache: false)
    }

    private func bundled(_ id: String) -> Data? {
        guard let url = Bundle.main.url(forResource: "reserve-\(id)", withExtension: "json") else { return nil }
        return try? Data(contentsOf: url)
    }

    // De webserver kan bij een ontbrekend bestand de HTML-startpagina met status 200 geven.
    static func validatedArea(_ data: Data?) -> String? {
        guard let data,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var segments = 0
        for key in ["runs", "lifts", "stations"] {
            guard let collection = object[key] as? [String: Any],
                  collection["type"] as? String == "FeatureCollection",
                  let features = collection["features"] as? [[String: Any]] else { return nil }
            for feature in features {
                guard let props = feature["properties"] as? [String: Any], props["id"] is String,
                      let geometry = feature["geometry"] as? [String: Any],
                      let coords = geometry["coordinates"] as? [Any], !coords.isEmpty else { return nil }
            }
            if key != "stations" { segments += features.count }
        }
        guard segments > 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func loadAreaData(areaId: String, preferCache: Bool = false, localOnly: Bool = false) async throws -> LoadedAreaJSON {
        let path = "areas/\(areaId).json"
        let cached = Self.validatedArea(await files.readData(path))
        if (preferCache || localOnly), let cached = cached ?? Self.validatedArea(bundled(areaId)) {
            return LoadedAreaJSON(dataJSON: cached, fromCache: true)
        }
        do {
            guard !localOnly else { throw URLError(.notConnectedToInternet) }
            let url = AppConstants.webBase.appendingPathComponent("data/areas/\(areaId).json")
            let data = try await fetchData(url)
            guard let text = Self.validatedArea(data) else { throw URLError(.cannotDecodeContentData) }
            try await files.writeData(data, to: path)
            return LoadedAreaJSON(dataJSON: text, fromCache: false)
        } catch {
            guard let text = cached ?? Self.validatedArea(bundled(areaId)) else { throw error }
            return LoadedAreaJSON(dataJSON: text, fromCache: true)
        }
    }

    /// Gebiedsgegevens ouder dan zes uur mogen worden ververst, net als de gebiedenlijst.
    func isStale(areaId: String) async -> Bool {
        guard let modified = await files.modificationDate("areas/\(areaId).json") else { return true }
        return !(0..<21_600).contains(-modified.timeIntervalSinceNow)
    }

    public func loadAreaShapeJSON(areaId: String, localOnly: Bool = false) async -> String? {
        if let cachedShapes {
            return cachedShapes[areaId]
        }
        let path = "ski-area-shapes.json"
        var rawData = await files.readData(path)
        if rawData == nil && !localOnly {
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
        guard let envelope = try? JSONDecoder().decode(SkiAreaIndexEnvelope.self, from: data), !envelope.areas.isEmpty,
              let encodedAreas = try? JSONEncoder().encode(envelope.areas),
              let areasJSON = String(data: encodedAreas, encoding: .utf8) else {
            return nil
        }
        return (envelope.areas, areasJSON)
    }
}

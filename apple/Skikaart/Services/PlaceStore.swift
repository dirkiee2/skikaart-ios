import Foundation

private struct TileJSONResponse: Decodable {
    let tiles: [String]?
}

/// Haalt plekken (hutten, restaurants, uitzichtpunten, toppen) uit OpenFreeMap-vectortegels (zoom 14).
public actor PlaceStore {
    private let files: FileStore
    private let session: URLSession
    private var vectorTemplate: String?

    public init(files: FileStore = .shared, session: URLSession = .shared) {
        self.files = files
        self.session = session
    }

    public func loadPlaces(area: SkiArea, core: SkiCore) async -> [Poi] {
        let cachePath = "places/\(area.id).json"
        if let cached: [Poi] = await files.readJSON(cachePath, as: [Poi].self) {
            return (try? await core.annotatePois(cached, maxMeters: 150)) ?? cached
        }

        guard let template = await resolveVectorTemplate() else { return [] }
        guard let tiles = try? await core.tileRange(bbox: area.b, zoom: 14), !tiles.isEmpty else { return [] }

        // Begrens tot hooguit 25 tegels (grote gebieden blijven vlot).
        let limited = Array(tiles.prefix(25))
        var rawPois: [Poi] = []

        await withTaskGroup(of: [Poi].self) { group in
            var active = 0
            for tile in limited {
                guard tile.count == 3 else { continue }
                let (z, x, y) = (tile[0], tile[1], tile[2])
                if active >= 6 {
                    if let batch = await group.next() {
                        rawPois.append(contentsOf: batch)
                    }
                    active -= 1
                }
                active += 1
                group.addTask { [session] in
                    let urlStr = template
                        .replacingOccurrences(of: "{z}", with: "\(z)")
                        .replacingOccurrences(of: "{x}", with: "\(x)")
                        .replacingOccurrences(of: "{y}", with: "\(y)")
                    guard let url = URL(string: urlStr) else { return [] }
                    var req = URLRequest(url: url)
                    req.timeoutInterval = 12
                    guard let (data, resp) = try? await session.data(for: req),
                          let http = resp as? HTTPURLResponse,
                          (200...299).contains(http.statusCode) else { return [] }
                    return (try? await core.poisFromTile(data: data, z: z, x: x, y: y)) ?? []
                }
            }
            for await batch in group {
                rawPois.append(contentsOf: batch)
            }
        }

        let deduped = (try? await core.dedupePois(rawPois)) ?? rawPois
        if !deduped.isEmpty {
            try? await files.writeJSON(deduped, to: cachePath)
        }
        return (try? await core.annotatePois(deduped, maxMeters: 150)) ?? deduped
    }

    private func resolveVectorTemplate() async -> String? {
        if let vectorTemplate { return vectorTemplate }
        guard let url = URL(string: "https://tiles.openfreemap.org/planet") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        guard let (data, _) = try? await session.data(for: req),
              let json = try? JSONDecoder().decode(TileJSONResponse.self, from: data),
              let first = json.tiles?.first else {
            return nil
        }
        vectorTemplate = first
        return first
    }
}

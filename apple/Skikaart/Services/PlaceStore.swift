import Foundation

private struct TileJSONResponse: Decodable {
    let tiles: [String]?
}

private struct CachedAreaPlaces: Codable {
    let pois: [Poi]
    let truncated: Bool
}

public struct PlacesLoadResult: Sendable, Equatable {
    public let pois: [Poi]
    public let truncated: Bool
}

/// Haalt plekken (hutten, restaurants, uitzichtpunten, toppen, voorzieningen) uit OpenFreeMap-vectortegels (zoom 14).
public actor PlaceStore {
    private let files: FileStore
    private let session: URLSession
    private var vectorTemplate: String?
    private var tileCache: [String: [Poi]] = [:]

    public init(files: FileStore = .shared, session: URLSession = .shared) {
        self.files = files
        self.session = session
    }

    public func loadPlaces(area: SkiArea, core: SkiCore) async -> [Poi] {
        await loadPlacesResult(area: area, core: core).pois
    }

    /// Laadt alle plekken voor de pistes/liften van een skigebied (tot 160 tegels, vanuit het midden).
    /// Gebruikt `places-v2/` zodat verouderde onvolledige v1-caches automatisch ververst worden.
    public func loadPlacesResult(area: SkiArea, core: SkiCore) async -> PlacesLoadResult {
        let cachePath = "places-v2/\(area.id).json"
        if let cached: CachedAreaPlaces = await files.readJSON(cachePath, as: CachedAreaPlaces.self) {
            let annotated = (try? await core.annotatePois(cached.pois, maxMeters: 150)) ?? cached.pois
            return PlacesLoadResult(pois: annotated, truncated: cached.truncated)
        }

        let centerLon = area.p.count >= 2 ? area.p[0] : ((area.b.count == 4) ? (area.b[0] + area.b[2]) / 2 : 0)
        let centerLat = area.p.count >= 2 ? area.p[1] : ((area.b.count == 4) ? (area.b[1] + area.b[3]) / 2 : 0)

        let plan: PoiTilePlan
        if let computed = try? await core.areaPoiTiles(bbox: area.b, centerLon: centerLon, centerLat: centerLat, zoom: 14, maxTiles: 160),
           !computed.tiles.isEmpty {
            plan = computed
        } else if let fallback = try? await core.tileRange(bbox: area.b, zoom: 14), !fallback.isEmpty {
            plan = PoiTilePlan(tiles: Array(fallback.prefix(160)), truncated: fallback.count > 160)
        } else {
            return PlacesLoadResult(pois: [], truncated: false)
        }

        let rawPois = await fetchTiles(plan.tiles, core: core)
        let deduped = (try? await core.dedupePois(rawPois)) ?? rawPois
        if !deduped.isEmpty {
            try? await files.writeJSON(CachedAreaPlaces(pois: deduped, truncated: plan.truncated), to: cachePath)
        }
        let annotated = (try? await core.annotatePois(deduped, maxMeters: 150)) ?? deduped
        return PlacesLoadResult(pois: annotated, truncated: plan.truncated)
    }

    /// Laadt plekken voor het zichtbare kaartbeeld (voor vrij rondkijken of reusachtige gebieden zoals Dolomiti Superski).
    public func loadPlacesForViewport(
        bbox: [Double],
        centerLon: Double,
        centerLat: Double,
        maxTiles: Int = 24,
        core: SkiCore
    ) async -> [Poi] {
        guard bbox.count == 4,
              let allTiles = try? await core.tileRange(bbox: bbox, zoom: 14),
              !allTiles.isEmpty else {
            return []
        }

        let cosLat = cos(centerLat * .pi / 180.0)
        let sorted = allTiles.sorted { a, b in
            Self.tileDistSq(a, lon: centerLon, lat: centerLat, cosLat: cosLat)
                < Self.tileDistSq(b, lon: centerLon, lat: centerLat, cosLat: cosLat)
        }
        let rawPois = await fetchTiles(Array(sorted.prefix(maxTiles)), core: core)
        return (try? await core.dedupePois(rawPois)) ?? rawPois
    }

    private func fetchTiles(_ tiles: [[Int]], core: SkiCore) async -> [Poi] {
        var result: [Poi] = []
        var missing: [[Int]] = []
        for tile in tiles {
            guard tile.count == 3 else { continue }
            let key = "\(tile[0])/\(tile[1])/\(tile[2])"
            if let cached = tileCache[key] {
                result.append(contentsOf: cached)
            } else {
                missing.append(tile)
            }
        }
        guard !missing.isEmpty else { return result }
        guard let template = await resolveVectorTemplate() else { return result }

        await withTaskGroup(of: (String, [Poi]?).self) { group in
            var active = 0
            for tile in missing {
                let (z, x, y) = (tile[0], tile[1], tile[2])
                let key = "\(z)/\(x)/\(y)"
                if active >= 8 {
                    if let (doneKey, batch) = await group.next() {
                        if let batch {
                            tileCache[doneKey] = batch
                            result.append(contentsOf: batch)
                        }
                    }
                    active -= 1
                }
                active += 1
                group.addTask { [session] in
                    let urlStr = template
                        .replacingOccurrences(of: "{z}", with: "\(z)")
                        .replacingOccurrences(of: "{x}", with: "\(x)")
                        .replacingOccurrences(of: "{y}", with: "\(y)")
                    guard let url = URL(string: urlStr) else { return (key, nil) }
                    var req = URLRequest(url: url)
                    req.timeoutInterval = 12
                    guard let (data, resp) = try? await session.data(for: req),
                          let http = resp as? HTTPURLResponse,
                          (200...299).contains(http.statusCode) else { return (key, nil) }
                    let parsed = (try? await core.poisFromTile(data: data, z: z, x: x, y: y)) ?? []
                    return (key, parsed)
                }
            }
            for await (doneKey, batch) in group {
                if let batch {
                    tileCache[doneKey] = batch
                    result.append(contentsOf: batch)
                }
            }
        }

        return result
    }

    private static func tileDistSq(_ tile: [Int], lon: Double, lat: Double, cosLat: Double) -> Double {
        guard tile.count == 3 else { return .infinity }
        let n = Double(1 << tile[0])
        let tileLon = ((Double(tile[1]) + 0.5) / n) * 360.0 - 180.0
        let latRad = atan(sinh(.pi * (1.0 - (2.0 * (Double(tile[2]) + 0.5)) / n)))
        let tileLat = latRad * 180.0 / .pi
        let dx = (tileLon - lon) * cosLat
        let dy = tileLat - lat
        return dx * dx + dy * dy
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

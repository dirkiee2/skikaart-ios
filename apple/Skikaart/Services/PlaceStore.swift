import Foundation

private struct TileJSONResponse: Decodable {
    let tiles: [String]?
}

private struct CachedAreaPlaces: Codable {
    let pois: [Poi]
    let truncated: Bool
    let verified: Bool?
}

public struct PlacesLoadResult: Sendable, Equatable {
    public let pois: [Poi]
    public let truncated: Bool
    public let saved: Bool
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

    func hasVerifiedPlaces(_ id: String) async -> Bool {
        let cached = await files.readJSON("places-v2/\(id).json", as: CachedAreaPlaces.self)
        return cached?.verified == true
    }

    public func loadPlaces(area: SkiArea, core: SkiCore) async -> [Poi] {
        await loadPlacesResult(area: area, core: core).pois
    }

    /// Laadt alle plekken voor de pistes/liften van een skigebied (tot 160 tegels, vanuit het midden).
    /// Gebruikt `places-v2/` zodat verouderde onvolledige v1-caches automatisch ververst worden.
    public func loadPlacesResult(area: SkiArea, core: SkiCore, offlineAreaJSON: String? = nil) async -> PlacesLoadResult {
        let cachePath = "places-v2/\(area.id).json"
        let cached = await files.readJSON(cachePath, as: CachedAreaPlaces.self)
        // Bestaande downloads blijven leesbaar. Controleer oude, mogelijk onvolledige
        // bestanden bij een expliciete download of reparatie.
        if let cached, offlineAreaJSON == nil || cached.verified == true {
            let annotated = (try? await core.annotatePois(cached.pois, maxMeters: 150)) ?? cached.pois
            return PlacesLoadResult(pois: annotated, truncated: cached.truncated, saved: cached.verified == true)
        }

        let centerLon = area.p.count >= 2 ? area.p[0] : ((area.b.count == 4) ? (area.b[0] + area.b[2]) / 2 : 0)
        let centerLat = area.p.count >= 2 ? area.p[1] : ((area.b.count == 4) ? (area.b[1] + area.b[3]) / 2 : 0)

        let plan: PoiTilePlan
        if let computed = try? await core.areaPoiTiles(bbox: area.b, centerLon: centerLon, centerLat: centerLat, zoom: 14, maxTiles: 160, areaJSON: offlineAreaJSON ?? ""),
           !computed.tiles.isEmpty {
            plan = computed
        } else if let fallback = try? await core.tileRange(bbox: area.b, zoom: 14), !fallback.isEmpty {
            plan = PoiTilePlan(tiles: Array(fallback.prefix(160)), truncated: fallback.count > 160)
        } else {
            return PlacesLoadResult(pois: cached?.pois ?? [], truncated: false, saved: false)
        }

        let batch = await fetchTiles(plan.tiles, core: core)
        let deduped = (try? await core.dedupePois(batch.pois)) ?? batch.pois
        var saved = false
        if batch.complete {
            do {
                try await files.writeJSON(CachedAreaPlaces(pois: deduped, truncated: plan.truncated, verified: true), to: cachePath)
                saved = true
            } catch {
                // Wel zichtbaar tijdens deze sessie, nog niet beschikbaar na herstart.
            }
        }
        let visible = batch.complete ? deduped : (cached?.pois ?? deduped)
        let annotated = (try? await core.annotatePois(visible, maxMeters: 150)) ?? visible
        return PlacesLoadResult(pois: annotated, truncated: plan.truncated || !batch.complete, saved: saved)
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
        let rawPois = await fetchTiles(Array(sorted.prefix(maxTiles)), core: core).pois
        return (try? await core.dedupePois(rawPois)) ?? rawPois
    }

    private func fetchTiles(_ tiles: [[Int]], core: SkiCore) async -> (pois: [Poi], complete: Bool) {
        var complete = !tiles.isEmpty
        var result: [Poi] = []
        var missing: [[Int]] = []
        for tile in tiles {
            guard tile.count == 3 else { complete = false; continue }
            let key = "\(tile[0])/\(tile[1])/\(tile[2])"
            if let cached = tileCache[key] {
                result.append(contentsOf: cached)
            } else {
                missing.append(tile)
            }
        }
        guard !missing.isEmpty else { return (result, complete) }
        guard let template = await resolveVectorTemplate() else { return (result, false) }

        await withTaskGroup(of: (String, [Poi]?, Int).self) { group in
            var active = 0
            var bytes = 0
            for tile in missing {
                let (z, x, y) = (tile[0], tile[1], tile[2])
                let key = "\(z)/\(x)/\(y)"
                if active >= 4 {
                    if let (doneKey, batch, size) = await group.next() {
                        bytes += size
                        if let batch {
                            tileCache[doneKey] = batch
                            result.append(contentsOf: batch)
                        } else { complete = false }
                    }
                    active -= 1
                    if bytes >= 9_000_000 { complete = false; break }
                }
                active += 1
                group.addTask { [session] in
                    let urlStr = template
                        .replacingOccurrences(of: "{z}", with: "\(z)")
                        .replacingOccurrences(of: "{x}", with: "\(x)")
                        .replacingOccurrences(of: "{y}", with: "\(y)")
                    guard let url = URL(string: urlStr) else { return (key, nil, 0) }
                    var req = URLRequest(url: url)
                    req.setValue("Skikaart/2.22 (nl.skikaart.app)", forHTTPHeaderField: "User-Agent")
                    req.timeoutInterval = 12
                    guard let (data, resp) = try? await session.data(for: req),
                          let http = resp as? HTTPURLResponse,
                          http.statusCode == 200, !data.isEmpty,
                          http.mimeType != "text/html" else { return (key, nil, 0) }
                    let parsed = try? await core.poisFromTile(data: data, z: z, x: x, y: y)
                    return (key, parsed, data.count)
                }
            }
            for await (doneKey, batch, _) in group {
                if let batch {
                    tileCache[doneKey] = batch
                    result.append(contentsOf: batch)
                } else { complete = false }
            }
        }

        if !complete { vectorTemplate = nil }
        return (result, complete)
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
        req.setValue("Skikaart/2.22 (nl.skikaart.app)", forHTTPHeaderField: "User-Agent")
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

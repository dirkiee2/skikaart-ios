import CoreGraphics
import Foundation
import ImageIO
import os

/// Laadt en decodeert Terrarium-PNG hoogtetegels (zoom 12) met lokale cache in `Documents/skikaart/dem/`
/// en levert een synchrone bilineaire hoogte-callback voor `SkiCore`.
public final class DEMStore: Sendable {
    public static let zoom = 12
    private static let tileSize = 256
    private static let urlTemplate = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"

    private let files: FileStore
    private let session: URLSession
    private let cache = OSAllocatedUnfairLock<[String: [Float]]>(initialState: [:])

    public init(files: FileStore = .shared, session: URLSession = .shared) {
        self.files = files
        self.session = session
    }

    /// Berekent de zoom-12 tegelcoördinaten voor een `[w, s, e, n]` bounding box.
    static func tileCount(for bbox: [Double], zoom: Int) -> Int {
        guard bbox.count == 4 else { return 0 }
        let a = lonLatToTile(lon: bbox[0], lat: bbox[3], zoom: zoom)
        let b = lonLatToTile(lon: bbox[2], lat: bbox[1], zoom: zoom)
        return (abs(b.0 - a.0) + 1) * (abs(b.1 - a.1) + 1)
    }

    public static func tileCoords(for bbox: [Double], zoom: Int = DEMStore.zoom) -> [(x: Int, y: Int)] {
        guard bbox.count == 4 else { return [] }
        let (txMin, tyMin) = lonLatToTile(lon: bbox[0], lat: bbox[3], zoom: zoom)
        let (txMax, tyMax) = lonLatToTile(lon: bbox[2], lat: bbox[1], zoom: zoom)
        let x0 = min(txMin, txMax)
        let x1 = max(txMin, txMax)
        let y0 = min(tyMin, tyMax)
        let y1 = max(tyMin, tyMax)
        var out: [(Int, Int)] = []
        for x in x0...x1 {
            for y in y0...y1 {
                out.append((x, y))
            }
        }
        return out
    }

    /// Laadt alle hoogtetegels voor een gebied vooraf in het geheugen (maximaal `maxConcurrent` tegelijk).
    @discardableResult
    public func preloadTiles(
        for bbox: [Double],
        maxConcurrent: Int = 6,
        requireDisk: Bool = false,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> (total: Int, failed: Int) {
        let coords = Self.tileCoords(for: bbox, zoom: Self.zoom)
        let total = coords.count
        guard total > 0 else {
            onProgress?(1, 1)
            return (0, 0)
        }

        var done = 0
        var failed = 0

        await withTaskGroup(of: Bool.self) { group in
            var active = 0
            for (x, y) in coords {
                if active >= maxConcurrent {
                    if let ok = await group.next() {
                        done += 1
                        if !ok { failed += 1 }
                        onProgress?(done, total)
                    }
                    active -= 1
                }
                active += 1
                group.addTask {
                    await self.ensureTileLoaded(x: x, y: y, requireDisk: requireDisk)
                }
            }
            for await ok in group {
                done += 1
                if !ok { failed += 1 }
                onProgress?(done, total)
            }
        }
        return (total, failed)
    }

    /// Laadt zonodig één hoogtetegel en geeft de bilineair geïnterpoleerde hoogte in meters.
    public func elevation(lon: Double, lat: Double) async -> Double? {
        let (tx, ty) = Self.lonLatToTile(lon: lon, lat: lat, zoom: Self.zoom)
        guard await ensureTileLoaded(x: tx, y: ty) else { return nil }
        return sampleSync(lon: lon, lat: lat)
    }

    /// Synchrone hoogtefunctie voor `SkiCore` nadat de tegels van het gebied vooraf geladen zijn.
    public func syncElevationProvider() -> ElevationProvider {
        { [self] lon, lat in
            self.sampleSync(lon: lon, lat: lat) ?? 0.0
        }
    }

    // MARK: - Interne decodering & interpolatie

    func checkDisk(for bbox: [Double]) async -> (total: Int, failed: Int) {
        let coords = Self.tileCoords(for: bbox)
        var failed = 0
        for (x,y) in coords {
            guard let data = await files.readData("dem/\(Self.zoom)-\(x)-\(y).png"),
                  Self.decodeTerrariumPNG(data) != nil else {
                failed += 1
                continue
            }
        }
        return (coords.count, failed)
    }

    private func ensureTileLoaded(x: Int, y: Int, requireDisk: Bool = false) async -> Bool {
        let key = "\(Self.zoom)-\(x)-\(y)"
        let alreadyCached = cache.withLock { $0[key] != nil }
        if alreadyCached && !requireDisk { return true }

        let relPath = "dem/\(key).png"
        if let pngData = await files.readData(relPath), let heights = Self.decodeTerrariumPNG(pngData) {
            cache.withLock { $0[key] = heights }
            return true
        }

        // Probeer een beschadigd bestand opnieuw. Vervang het pas na een geldige decodering.
        let urlStr = Self.urlTemplate
            .replacingOccurrences(of: "{z}", with: String(Self.zoom))
            .replacingOccurrences(of: "{x}", with: String(x))
            .replacingOccurrences(of: "{y}", with: String(y))
        guard let url = URL(string: urlStr) else { return false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        req.timeoutInterval = 15
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let heights = Self.decodeTerrariumPNG(data) else { return false }
        do {
            try await files.writeData(data, to: relPath)
        } catch {
            return false
        }
        cache.withLock { $0[key] = heights }
        return true
    }

    private func sampleSync(lon: Double, lat: Double) -> Double? {
        let (wx, wy) = Self.lonLatToWorldPixel(lon: lon, lat: lat, zoom: Self.zoom)
        let tx = Int(floor(wx / Double(Self.tileSize)))
        let ty = Int(floor(wy / Double(Self.tileSize)))
        let key = "\(Self.zoom)-\(tx)-\(ty)"
        guard let heights = cache.withLock({ $0[key] }), heights.count == Self.tileSize * Self.tileSize else {
            return nil
        }

        let maxIdx = Double(Self.tileSize) - 1.001
        let px = min(maxIdx, max(0.0, wx - Double(tx * Self.tileSize) - 0.5))
        let py = min(maxIdx, max(0.0, wy - Double(ty * Self.tileSize) - 0.5))
        let x0 = Int(floor(px))
        let y0 = Int(floor(py))
        let fx = px - Double(x0)
        let fy = py - Double(y0)

        let row0 = y0 * Self.tileSize
        let row1 = (y0 + 1) * Self.tileSize
        let h00 = Double(heights[row0 + x0])
        let h10 = Double(heights[row0 + x0 + 1])
        let h01 = Double(heights[row1 + x0])
        let h11 = Double(heights[row1 + x0 + 1])

        let top = h00 * (1.0 - fx) + h10 * fx
        let bottom = h01 * (1.0 - fx) + h11 * fx
        return top * (1.0 - fy) + bottom * fy
    }

    private static func lonLatToWorldPixel(lon: Double, lat: Double, zoom: Int) -> (Double, Double) {
        let scale = Double(tileSize) * pow(2.0, Double(zoom))
        let x = ((lon + 180.0) / 360.0) * scale
        let clampedLat = min(85.05112878, max(-85.05112878, lat))
        let rad = clampedLat * .pi / 180.0
        let y = ((1.0 - log(tan(rad) + 1.0 / cos(rad)) / .pi) / 2.0) * scale
        return (x, y)
    }

    private static func lonLatToTile(lon: Double, lat: Double, zoom: Int) -> (Int, Int) {
        let (wx, wy) = lonLatToWorldPixel(lon: lon, lat: lat, zoom: zoom)
        let limit = (1 << zoom) - 1
        let tx = min(limit, max(0, Int(floor(wx / Double(tileSize)))))
        let ty = min(limit, max(0, Int(floor(wy / Double(tileSize)))))
        return (tx, ty)
    }

    /// Decodeert een 256×256 Terrarium-PNG zonder premultiplicatie zodat R, G en B exact behouden blijven.
    private static func decodeTerrariumPNG(_ data: Data) -> [Float]? {
        guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
              cgImage.width == tileSize, cgImage.height == tileSize else {
            return nil
        }
        let w = tileSize
        let h = tileSize
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue

        let drawn = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .none
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }

        var heights = [Float](repeating: 0, count: w * h)
        for idx in 0..<(w * h) {
            let base = idx * 4
            let r = Float(rgba[base])
            let g = Float(rgba[base + 1])
            let b = Float(rgba[base + 2])
            heights[idx] = r * 256.0 + g + b / 256.0 - 32768.0
        }
        return heights
    }
}

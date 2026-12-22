import Foundation
import Network
import Testing
@testable import Skikaart

private actor TileRequests {
    private(set) var count = 0
    func register() { count += 1 }
}

@Suite("MapLibre op de simulator")
struct NativeOfflineTests {
    private final class ResourceBundle: NSObject {}

    @MainActor @Test func downloadBudget() {
        let arena = [11.83345, 47.097545, 12.21175, 47.354555]
        #expect(OfflineStore.downloadZoom(for: arena) == 15)
        for z in 10...14 {
            #expect(DEMStore.tileCount(for: arena, zoom: z) == DEMStore.tileCoords(for: arena, zoom: z).count)
        }
        #expect(OfflineStore.downloadZoom(for: [11, 47, 12, 48]) < 14)
        #expect(OfflineStore.downloadZoom(for: [-170, -60, 170, 60]) < 10)
    }

    // De echte grenzen van gebieden die in 2.22.0 op de limiet van 36 MB stukliepen.
    @MainActor @Test func largeResortsStayWithinProviderLimit() throws {
        for name in ["KitzSki", "Ski amadé", "Dolomiti Superski", "Les Portes du Soleil"] {
            let area = try #require(try Self.bundledArea(name), "\(name) ontbreekt in de meegeleverde lijst")
            let bounds = OfflineStore.paddedBounds(for: area)
            let zoom = OfflineStore.downloadZoom(for: bounds)
            #expect(zoom >= 11, "\(name): zoom \(zoom)")
            let tiles = (10...min(14, zoom)).reduce(0) { $0 + DEMStore.tileCount(for: bounds, zoom: $1) }
            #expect(tiles <= 2_500, "\(name): \(tiles) tegels")
            let relief = (10...OfflineStore.reliefZoom(for: bounds)).reduce(0) { $0 + DEMStore.tileCount(for: bounds, zoom: $1) }
            #expect(relief <= 200, "\(name): \(relief) reliëftegels")
            #expect((20...130).contains(OfflineStore.estimateMB(for: area)), "\(name): \(OfflineStore.estimateMB(for: area)) MB")
        }
    }

    private static func bundledArea(_ name: String) throws -> SkiArea? {
        struct Index: Decodable { let areas: [SkiArea] }
        let url = try #require(Bundle.main.url(forResource: "reserve-index", withExtension: "json"))
        return try JSONDecoder().decode(Index.self, from: Data(contentsOf: url)).areas
            .filter { $0.n.hasPrefix(name) }.max { $0.km < $1.km }
    }

    @MainActor @Test func offlineStyleSkipsUnusedReliefAndCapsDetail() async throws {
        let style = try await SkiCore().nativeBaseStyleJSON()
        func sources(_ text: String) throws -> [String: [String: Any]] {
            let root = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            return try #require(root["sources"] as? [String: [String: Any]])
        }
        #expect(try sources(style)["terrain"] != nil)
        let offline = try sources(OfflineStore.offlineStyle(style, reliefZoom: 12))
        #expect(Set(offline.keys) == ["openmaptiles", "hillshade"])
        #expect(offline["hillshade"]?["maxzoom"] as? Int == 12)
        #expect(OfflineStore.offlineStyle("geen json", reliefZoom: 12) == "geen json")
    }

    @MainActor @Test func downloadReopenAndDetectLostMap() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let url = try #require(Bundle(for: ResourceBundle.self).url(forResource: "mini-area", withExtension: "json"))
        struct Fixture: Decodable { let areas: [SkiArea] }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let area = try #require(fixture.areas.first)

        // Alleen loopback. Een willekeurige poort voorkomt dat de tegels al in de cache zitten.
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters, on: .any)
        defer { listener.cancel() }
        let requests = TileRequests()
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAIAAADTED8xAAAA1UlEQVR4nO3BMQEAAADCoPVP7WULoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAGwEtAAHMpTgHAAAAAElFTkSuQmCC"))
        let response = Data("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(png.count)\r\nConnection: close\r\n\r\n".utf8) + png
        let queue = DispatchQueue(label: "SkikaartTests.tiles")
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                guard let data, String(decoding: data, as: UTF8.self).contains(".png") else {
                    connection.cancel()
                    return
                }
                Task { await requests.register() }
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        // Vóór .ready kan NWListener al een niet-nil poort met waarde nul geven.
        let (ready, signal) = AsyncStream<Bool>.makeStream()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: signal.yield(true)
            case .failed, .cancelled: signal.yield(false)
            default: return
            }
            signal.finish()
        }
        listener.start(queue: queue)
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            signal.finish()
        }
        defer { timeout.cancel() }
        var events = ready.makeAsyncIterator()
        let started = await events.next()
        try #require(started == true)
        let port = try #require(listener.port?.rawValue)
        try #require(port > 0)
        let style = #"{"version":8,"sources":{"terrain":{"type":"raster","tileSize":256,"tiles":["http://127.0.0.1:\#(port)/{z}/{x}/{y}.png"]}},"layers":[{"id":"terrain","type":"raster","source":"terrain"}]}"#
        let store = OfflineStore(files: files)
        let id = UUID().uuidString
        let bytes = try await store.downloadMapPack(area: area, bounds: [12.10, 47.21, 12.101, 47.211],
                                                     packId: id, style: style, stallTimeout: .seconds(20))
        let count = await requests.count
        #expect(count >= 6)
        #expect(bytes > 0)
        listener.cancel()

        let old = OfflineRecord(areaId: area.id, name: area.n, packId: id, savedAt: 1, bytes: bytes,
                                complete: true, placesOk: true, demTotal: 1, demFailed: 0, pendingPackId: "interrupted")
        let path = "offline-areas.json"
        try await files.writeJSON([area.id: old], to: path)
        let reopened = OfflineStore(files: files)
        await reopened.loadRecords()
        #expect(reopened.record(for: area.id)?.isFull == true)
        #expect(reopened.record(for: area.id)?.pendingPackId == nil)
        #expect(reopened.errorByArea[area.id] != nil)
        await reopened.checkSaved(area)
        #expect(reopened.record(for: area.id)?.isPartial == true)
        #expect(reopened.record(for: area.id)?.placesOk == false)
        #expect(reopened.record(for: area.id)?.packId == id)
        await reopened.removeArea(area.id)
        try await files.writeJSON([area.id: old], to: path)
        let missing = OfflineStore(files: files)
        await missing.loadRecords()
        #expect(missing.record(for: area.id) == nil)
        #expect(missing.errorByArea[area.id] != nil)
    }
}

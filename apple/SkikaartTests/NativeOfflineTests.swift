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
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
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
        listener.start(queue: queue)
        for _ in 0..<100 where listener.port == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let port = try #require(listener.port?.rawValue)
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
        await reopened.removeArea(area.id)
        try await files.writeJSON([area.id: old], to: path)
        let missing = OfflineStore(files: files)
        await missing.loadRecords()
        #expect(missing.record(for: area.id) == nil)
        #expect(missing.errorByArea[area.id] != nil)
    }
}

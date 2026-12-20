import Foundation
import Testing
@testable import Skikaart

private final class TileStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let type: String
        let data: Data
        if url.path == "/planet" {
            type = "application/json"
            data = Data(#"{"tiles":["https://example.test/{z}/{x}/{y}.pbf"]}"#.utf8)
        } else if url.pathExtension == "png", url.lastPathComponent == "2048.png" {
            type = "image/png"
            // 256 × 256 zwarte pixels in Terrarium-formaat.
            data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAQAAAAEACAIAAADTED8xAAAA1UlEQVR4nO3BMQEAAADCoPVP7WULoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAGwEtAAHMpTgHAAAAAElFTkSuQmCC")!
        } else {
            type = "text/html"
            data = Data("<html>Geen gegevens</html>".utf8)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

struct OfflineRecoveryTests {
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TileStub.self]
        return URLSession(configuration: config)
    }

    @Test func repairsCorruptElevationFileAndRejectsHTML() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        try await files.writeString("defect", to: "dem/12-2048-2048.png")
        let dem = DEMStore(files: files, session: session())
        let loaded = await dem.elevation(lon: 0, lat: -0.01)
        #expect(loaded == -32768)
        let saved = await files.readData("dem/12-2048-2048.png")
        #expect(saved?.starts(with: [137, 80, 78, 71]) == true)
        let invalid = await dem.elevation(lon: 0, lat: 0.01)
        #expect(invalid == nil)
        let poisoned = await files.exists("dem/12-2048-2047.png")
        #expect(!poisoned)
    }

    @Test func failedPlaceDownloadKeepsEarlierListAndAllowsRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let url = try #require(Bundle(for: TileStub.self).url(forResource: "mini-area", withExtension: "json"))
        struct Fixture: Decodable { let areas: [SkiArea] }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let area = try #require(fixture.areas.first)
        let path = "places-v2/\(area.id).json"
        let old = #"{"pois":[{"id":"hut","name":"Testhut","kind":"restaurant","lon":10.295,"lat":47.01}],"truncated":false}"#
        try await files.writeString(old, to: path)
        let store = PlaceStore(files: files, session: session())
        let core = try SkiCore()
        let result = await store.loadPlacesResult(area: area, core: core, offlineAreaJSON: "")
        #expect(!result.saved)
        #expect(result.pois.first?.name == "Testhut")
        let after = await files.readString(path)
        #expect(after == old)
    }
}

extension OfflineRecoveryTests {
    @Test func checkReadsDiskEvenWhenTileIsStillInMemory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let dem = DEMStore(files: files, session: session())
        let box = [0.0, -0.01, 0.001, -0.009]
        _ = await dem.preloadTiles(for: box)
        let first = await dem.checkDisk(for: box)
        #expect(first.total == 1 && first.failed == 0)
        try await files.writeString("kapot", to: "dem/12-2048-2048.png")
        let bad = await dem.checkDisk(for: box)
        #expect(bad.failed == 1)
        let retry = await dem.preloadTiles(for: box, requireDisk: true)
        #expect(retry.failed == 0)
        let final = await dem.checkDisk(for: box)
        #expect(final.failed == 0)
    }

    @Test func oneProgressScaleAcrossMapAndData() {
        func percent(_ phase: OfflinePhase, _ value: Int) -> Int {
            OfflineProgressState(areaId: "test", mode: .full, phase: phase, percent: value, bytes: 0).displayedPercent
        }
        #expect(percent(.data, 100) == 15)
        #expect(percent(.map, 0) == 15)
        #expect(percent(.map, 100) == 99)
    }
}

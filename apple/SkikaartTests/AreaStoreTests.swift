import Foundation
import Testing
@testable import Skikaart

struct AreaStoreTests {
    @Test func rejectsInvalidAreaResponses() {
        for text in ["<!doctype html>", "{}", #"{"runs":{},"lifts":{},"stations":{}}"#] {
            #expect(AreaStore.validatedArea(Data(text.utf8)) == nil)
        }
    }

    @Test func zillertalOpensWithoutNetworkEvenWithBrokenCache() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        try await files.writeString("<html>", to: "areas/bbbfaa27816f.json")
        let store = AreaStore(files: files)
        let area = try await store.loadAreaData(areaId: "bbbfaa27816f", localOnly: true)
        #expect(area.fromCache)
        #expect(area.dataJSON.contains("downhill"))
    }
}

extension AreaStoreTests {
    @Test func firstLaunchHasZillertalFromBackup() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TileStub.self]
        let session = URLSession(configuration: config)
        let store = AreaStore(files: FileStore(rootURL: root), session: session)
        let index = try await store.loadIndex()
        #expect(index.fromCache)
        #expect(index.areas.contains { $0.id == "bbbfaa27816f" })
        let slopes = try await store.loadAreaData(areaId: "bbbfaa27816f", preferCache: true)
        #expect(slopes.fromCache)
    }
}

extension AreaStoreTests {
    @Test func downloadsStayOutOfBackupButUserDataDoesNot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func excluded(_ path: String) throws -> Bool {
            // Een nieuwe URL, anders komt de waarde uit de cache van URL.
            try URL(fileURLWithPath: root.appendingPathComponent(path).path)
                .resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup ?? false
        }
        let files = FileStore(rootURL: root)
        try await files.writeString("tegel", to: "dem/12-1-1.png")
        try await files.writeString("{}", to: "ski-areas.json")
        try await files.writeString("{}", to: "ski-areas.json")
        try await files.writeString("{}", to: "days/2026-02-10.json")
        #expect(try excluded("dem"))
        #expect(try excluded("ski-areas.json"))
        #expect(try !excluded("days"))
        // Een map uit een eerdere versie krijgt de markering bij het opstarten.
        try FileManager.default.createDirectory(at: root.appendingPathComponent("areas"), withIntermediateDirectories: true)
        #expect(try !excluded("areas"))
        await files.excludeDownloadsFromBackup()
        #expect(try excluded("areas"))
        #expect(try !excluded("days"))
    }

    @Test func savedAreaBecomesStaleAfterSixHours() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let store = AreaStore(files: files)
        #expect(await store.isStale(areaId: "test"))
        try await files.writeString("{}", to: "areas/test.json")
        #expect(await !store.isStale(areaId: "test"))
        let path = root.appendingPathComponent("areas/test.json").path
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -30_000)], ofItemAtPath: path)
        #expect(await store.isStale(areaId: "test"))
    }
}

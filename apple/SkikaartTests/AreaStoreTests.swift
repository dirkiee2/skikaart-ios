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

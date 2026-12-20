import Foundation
import Testing
@testable import Skikaart

@Suite("Over de Skikaart")
struct AboutLinksTests {
    @Test("Privacy- en support-URL wijzen naar de web-app")
    func privacyAndSupportURLs() {
        #expect(AppConstants.privacyURL.absoluteString == "https://ski-app.skikaart.workers.dev/privacy")
        #expect(AppConstants.supportURL.absoluteString == "https://ski-app.skikaart.workers.dev/support")
    }

    @Test func localMapEngineAndNotices() throws {
        let bundle = Bundle(for: FamilyModel.self)
        let source = try #require(bundle.url(forResource: "SourceNotices", withExtension: "txt"))
        let text = try String(contentsOf: source, encoding: .utf8)
        #expect(text.contains("Austria terrain data"))
        #expect(text.contains("MapLibre contributors"))
        let engine = try #require(bundle.url(forResource: "MapEngine", withExtension: "txt"))
        let code = try String(contentsOf: engine, encoding: .utf8)
        #expect(code.contains("maplibregl"))
        #expect(code.contains(".maplibregl-map"))
    }
}

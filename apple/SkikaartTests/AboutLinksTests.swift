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
}

import Foundation
import Testing
@testable import Skikaart

/// Controleert de privacymanifesten van app en widget tegen `docs/app-store/gegevensinventaris.md`.
@Suite("Privacymanifest")
struct PrivacyManifestTests {
    /// De app-bundel (de testbundel draait in de app als host).
    private var appBundle: Bundle { Bundle(for: FamilyModel.self) }

    private func loadManifest(in bundle: Bundle) throws -> [String: Any] {
        let url = try #require(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let data = try Data(contentsOf: url)
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func userDefaultsReasons(_ plist: [String: Any]) throws -> Set<String> {
        let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = try #require(apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" })
        return Set(defaults["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
    }

    @Test("App-manifest: geen tracking, UserDefaults-redenen en de familiegegevens uit de inventaris")
    func appManifest() throws {
        let plist = try loadManifest(in: appBundle)
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        #expect((plist["NSPrivacyTrackingDomains"] as? [String])?.isEmpty == true)
        #expect(try userDefaultsReasons(plist) == ["CA92.1", "1C8F.1"])

        let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let dates = try #require(apis.first { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryFileTimestamp" })
        #expect(dates["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["C617.1"])
        let collected = try #require(plist["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        let types = Set(collected.compactMap { $0["NSPrivacyCollectedDataType"] as? String })
        #expect(types == [
            "NSPrivacyCollectedDataTypePreciseLocation",
            "NSPrivacyCollectedDataTypeName",
            "NSPrivacyCollectedDataTypeUserID",
            "NSPrivacyCollectedDataTypeOtherUserContent",
            "NSPrivacyCollectedDataTypeEmailsOrTextMessages",
            "NSPrivacyCollectedDataTypeEmailAddress",
            "NSPrivacyCollectedDataTypeCustomerSupport",
            "NSPrivacyCollectedDataTypeOtherDiagnosticData",
        ])
        for entry in collected {
            #expect(entry["NSPrivacyCollectedDataTypeLinked"] as? Bool == true)
            #expect(entry["NSPrivacyCollectedDataTypeTracking"] as? Bool == false)
            #expect(entry["NSPrivacyCollectedDataTypePurposes"] as? [String] == ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
    }

    @Test("Widget-manifest: alleen UserDefaults via de App Group, niets verzameld")
    func widgetManifest() throws {
        let plugIns = try #require(appBundle.builtInPlugInsURL)
        let widget = try #require(Bundle(url: plugIns.appendingPathComponent("SkikaartWidgetExtension.appex")))
        let plist = try loadManifest(in: widget)
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        #expect(try userDefaultsReasons(plist) == ["1C8F.1"])
    }
}

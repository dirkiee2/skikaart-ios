import SwiftUI

/// Laatste sectie van "Bewaard": privacybeleid, hulp & contact, bronvermelding en versie.
struct AboutSection: View {
    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return "Versie \(version)"
    }

    var body: some View {
        Section {
            Link(destination: AppConstants.privacyURL) {
                Label("Privacybeleid", systemImage: "hand.raised")
            }
            .accessibilityIdentifier("about.privacy")

            Link(destination: AppConstants.supportURL) {
                Label("Hulp & contact", systemImage: "questionmark.circle")
            }
            .accessibilityIdentifier("about.support")
        } header: {
            Text("Over de Skikaart")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap, ondergrond via OpenFreeMap, hoogtes uit de Terrarium-hoogtetegels (AWS Open Data), weer via Open-Meteo.")
                Text(versionText)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

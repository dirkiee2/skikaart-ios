import SwiftUI

/// Laatste sectie van "Bewaard": privacybeleid, hulp & contact, bronvermelding en versie.
struct AboutSection: View {
    @State private var showSources = false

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
            Button { showSources = true } label: {
                Label("Bronnen en licenties", systemImage: "book.closed")
            }
            .accessibilityIdentifier("about.sources")
            .sheet(isPresented: $showSources) { SourceNotices() }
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

private struct SourceNotices: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Kaart en pistes") {
                    Text("OpenFreeMap © OpenMapTiles. Data from OpenSkiData / OpenSkiMap.org, © OpenStreetMap contributors (ODbL), Skimap.org, Who's On First, © Mapterhorn")
                    Text("Pistes en liften zijn per skigebied gegroepeerd. De hoogtes en routes zijn schattingen. Volg ter plaatse de borden.")
                    Link("OpenStreetMap en de ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Link("OpenSkiData en brongegevens", destination: URL(string: "https://openskidata.org/#license")!)
                    Link("Open Database License 1.0", destination: URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!)
                    Text("Gebiedsbestanden onder ODbL 1.0 vind je op ski-app.skikaart.workers.dev/data/areas/<gebieds-ID>.json.")
                    Link("Lijst met gebieds-ID’s", destination: URL(string: "https://ski-app.skikaart.workers.dev/data/ski-areas.json")!)
                }
                Section("Bergweer") {
                    Text("Verwachtingen van Open-Meteo, omgerekend en samengevat voor het dal en de top.")
                    Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                    Link("Creative Commons BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                }
                Section("Hoogtedata en software") {
                    if let url = Bundle.main.url(forResource: "SourceNotices", withExtension: "txt"),
                       let text = try? String(contentsOf: url, encoding: .utf8) {
                        Text(verbatim: text).font(.footnote).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Bronnen en licenties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Sluit") { dismiss() } } }
        }
    }
}

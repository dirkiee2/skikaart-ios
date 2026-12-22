import CoreLocation
import SwiftUI

struct RescuePosition {
    let coordinate: CLLocationCoordinate2D
    let measured: Date
    let accuracy: Int
    let altitude: Int?

    init?(_ location: CLLocation, now: Date) {
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              (0...100).contains(location.horizontalAccuracy),
              (-5..<30).contains(now.timeIntervalSince(location.timestamp)) else { return nil }
        coordinate = location.coordinate
        measured = location.timestamp
        accuracy = Int(ceil(location.horizontalAccuracy))
        altitude = (0...50).contains(location.verticalAccuracy) && (-500...9000).contains(location.altitude)
            ? Int(location.altitude.rounded()) : nil
    }

    var coordinates: String {
        String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"),
               coordinate.latitude, coordinate.longitude)
    }
}

struct RescueNumber: Equatable, Identifiable {
    let number: String
    let title: String
    var id: String { number }

    /// Bij een landsgrens tonen we de nummers van beide landen. Zonder positie de alpine nummers naast 112.
    /// Bronnen: rega.ch (1414, in Wallis 144) en bergrettung.at (140).
    static func list(countries: Set<String>) -> [RescueNumber] {
        let austria = [RescueNumber(number: "140", title: "Bergredding in Oostenrijk")]
        let switzerland = [RescueNumber(number: "1414", title: "Rega, bergredding in Zwitserland"),
                           RescueNumber(number: "144", title: "Ambulance in Zwitserland, in Wallis ook bergredding")]
        let europe = RescueNumber(number: "112", title: "Europees noodnummer")
        guard !countries.isEmpty else { return [europe] + austria + switzerland }
        var result: [RescueNumber] = []
        if !countries.isDisjoint(with: ["US", "CA"]) { result.append(.init(number: "911", title: "Noodnummer in de VS en Canada")) }
        if countries.contains("JP") { result.append(.init(number: "119", title: "Ambulance en brandweer in Japan")) }
        if countries.contains("AU") { result.append(.init(number: "000", title: "Noodnummer in Australië")) }
        if countries.contains("NZ") { result.append(.init(number: "111", title: "Noodnummer in Nieuw-Zeeland")) }
        if result.isEmpty { result.append(europe) }
        if countries.contains("AT") { result += austria }
        if countries.contains("CH") { result += switzerland }
        return result
    }

    /// Landen van skigebieden binnen 12 km, anders het dichtstbijzijnde gebied binnen 60 km.
    static func countries(near spot: CLLocationCoordinate2D?, areas: [SkiArea]) -> Set<String> {
        guard let spot, CLLocationCoordinate2DIsValid(spot) else { return [] }
        let kmPerDegree = 111.2
        let lonScale = cos(spot.latitude * .pi / 180)
        var close: Set<String> = []
        var nearest: (km: Double, country: String)?
        for area in areas where !area.c.isEmpty && area.p.count >= 2 && area.b.count == 4 {
            // Afstand tot de gebiedsgrens: nul binnen het gebied.
            let dx = max(area.b[0] - spot.longitude, 0, spot.longitude - area.b[2]) * lonScale
            let dy = max(area.b[1] - spot.latitude, 0, spot.latitude - area.b[3])
            let km = (dx * dx + dy * dy).squareRoot() * kmPerDegree
            if km <= 12 { close.insert(area.c) }
            if km < nearest?.km ?? 60 { nearest = (km, area.c) }
        }
        if !close.isEmpty { return close }
        return nearest.map { [$0.country] } ?? []
    }
}

struct MountainSafetyView: View {
    let location: LocationService
    let areas: [SkiArea]
    /// Het geopende gebied of het kaartbeeld, zolang er geen GPS-meting is.
    let mapSpot: CLLocationCoordinate2D?
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var locating = false
    @State private var call: String?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(numbers) { phone($0.number, title: $0.title) }
                } footer: {
                    Text("Bel bij nood meteen. Wacht niet op GPS. Staat jouw land er niet bij? Gebruik buiten Europa het lokale noodnummer. Deze app verstuurt geen noodsignaal.")
                }
                Section("Mijn positie") {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        if location.showsUserLocation, let fix = location.lastFix,
                           let point = RescuePosition(fix, now: tick.date) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Breedtegraad, lengtegraad").font(.caption)
                                Text(point.coordinates).font(.title3.bold()).monospacedDigit()
                                    .textSelection(.enabled).privacySensitive()
                                Text("Gemeten om \(point.measured, style: .time) · ±\(point.accuracy) m")
                                    .font(.footnote).foregroundStyle(.secondary)
                                if let meters = point.altitude { Text("Hoogte circa \(meters) m") }
                                ShareLink(item: "GPS · \(point.coordinates) · \(point.measured.formatted(date: .abbreviated, time: .standard)) · ±\(point.accuracy) m") {
                                    Label("Deel deze meting", systemImage: "square.and.arrow.up")
                                }.buttonStyle(.borderless)
                            }
                        } else {
                            Text(locating ? "Positie bepalen…" : "Geen recente, nauwkeurige meting. Noem de piste, lift of het nummer van een bord.")
                        }
                    }
                    if location.authorizationStatus == .denied || location.authorizationStatus == .restricted {
                        Button("Locatie-instellingen") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    } else {
                        Button { Task { await refresh() } } label: {
                            Label("GPS bijwerken", systemImage: "location")
                        }.disabled(locating)
                    }
                }
                Section("Vertel de meldkamer") {
                    Text("Waar ben je? Wat is er gebeurd? Hoeveel mensen hebben hulp nodig? Blijf bereikbaar en volg de aanwijzingen.")
                }
            }
            .navigationTitle("Hulp op de berg")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Sluit") { dismiss() } } }
            .task { if location.showsUserLocation { await refresh() } }
            .alert("Bellen lukt niet", isPresented: $failed) {
                Button("Sluit", role: .cancel) {}
            } message: { Text("Bel zelf via Telefoon of vraag iemand in de buurt om hulp.") }
        }
    }

    private var numbers: [RescueNumber] {
        RescueNumber.list(countries: RescueNumber.countries(near: location.lastCoordinate ?? mapSpot, areas: areas))
    }

    private func phone(_ number: String, title: String) -> some View {
        Button {
            call = number
        } label: {
            HStack {
                Label(number, systemImage: "phone.fill").font(.title2.bold()).foregroundStyle(.red)
                Text(title).foregroundStyle(.primary)
            }.frame(minHeight: 50)
        }
        .accessibilityIdentifier("rescue.\(number)")
        .confirmationDialog(title, isPresented: Binding(get: { call == number }, set: { if !$0 { call = nil } }),
                            titleVisibility: .visible) {
            Button("Bel \(number)") {
                if let url = URL(string: "tel:\(number)") {
                    openURL(url) { accepted in if !accepted { failed = true } }
                }
            }
            Button("Annuleer", role: .cancel) {}
        }
    }

    private func refresh() async {
        guard !locating else { return }
        locating = true
        _ = await location.requestCurrentLocation()
        locating = false
    }
}

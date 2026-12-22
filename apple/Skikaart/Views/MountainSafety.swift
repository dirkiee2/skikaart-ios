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

struct MountainSafetyView: View {
    let location: LocationService
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var locating = false
    @State private var call: String?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    phone("112", title: "Europees noodnummer")
                    phone("140", title: "Bergredding in Oostenrijk")
                } footer: {
                    Text("Bel bij nood meteen. Wacht niet op GPS. Gebruik buiten Europa het lokale noodnummer. Deze app verstuurt geen noodsignaal.")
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

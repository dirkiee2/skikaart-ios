import SwiftUI

struct ReturnPoint: Codable, Equatable {
    let areaID: String
    let label: String
    let lon: Double
    let lat: Double

    var endpoint: RouteEndpoint { .init(label: label, lon: lon, lat: lat) }

    static func read(_ data: Data, for id: String) -> Self? {
        guard let value = try? JSONDecoder().decode(Self.self, from: data),
              value.areaID == id, !value.label.isEmpty,
              (-180...180).contains(value.lon), (-90...90).contains(value.lat) else { return nil }
        return value
    }
}

struct ReturnPointControl: View {
    @Bindable var model: AppModel
    let areaID: String
    let candidate: ReturnPoint?
    let compact: Bool
    @AppStorage private var saved: Data
    @State private var changing = false
    @State private var planning = false

    init(model: AppModel, areaID: String, candidate: ReturnPoint? = nil, compact: Bool = false) {
        self.model = model
        self.areaID = areaID
        self.candidate = candidate
        self.compact = compact
        _saved = AppStorage(wrappedValue: Data(), "returnPoint." + areaID)
    }

    private var point: ReturnPoint? { .read(saved, for: areaID) }

    var body: some View {
        if let candidate {
            Button {
                changing = true
            } label: {
                Label(candidate == point ? "Terugpunt verwijderen" : "Bewaar als terugpunt",
                      systemImage: candidate == point ? "house.fill" : "house")
                    .frame(minHeight: 40)
            }
            .accessibilityIdentifier("return.set")
            .confirmationDialog(candidate == point ? "Terugpunt verwijderen?" : "Terug naar \(candidate.label)?",
                                isPresented: $changing, titleVisibility: .visible) {
                if candidate == point {
                    Button("Verwijder terugpunt", role: .destructive) { saved = Data() }
                } else {
                    Button(point == nil ? "Bewaar op deze iPhone" : "Vervang terugpunt") {
                        if let encoded = try? JSONEncoder().encode(candidate) { saved = encoded }
                    }
                }
                Button("Annuleer", role: .cancel) {}
            } message: {
                if let point, point != candidate { Text("Je huidige terugpunt is \(point.label).") }
            }
        } else if let point {
            if compact {
                routeButton(point)
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        routeButton(point).buttonStyle(.bordered)
                        Spacer()
                        Button(role: .destructive) { changing = true } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel("Terugpunt verwijderen")
                        .confirmationDialog("Terugpunt verwijderen?", isPresented: $changing, titleVisibility: .visible) {
                            Button("Verwijder terugpunt", role: .destructive) { saved = Data() }
                        }
                    }
                    Text("Controleer zelf of de liften en pistes nog open zijn.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func routeButton(_ target: ReturnPoint) -> some View {
        Button {
            planning = true
            Task {
                defer { planning = false }
                let location = await model.location.requestCurrentLocation()
                guard model.activeArea?.id == target.areaID, model.selectedTab == .map, point == target,
                      model.activeMapSheet == nil || model.activeMapSheet == .area else { return }
                model.routeDraft.from = nil
                let start = location.map { RouteEndpoint(label: "Mijn locatie", lon: $0.longitude, lat: $0.latitude) }
                model.openRoute(to: target.endpoint, from: start)
            }
        } label: {
            Label(planning ? "Locatie bepalen…" : "Terug · \(target.label)", systemImage: "house.fill")
                .lineLimit(compact ? 1 : 2).font(.subheadline.weight(.semibold))
                .frame(minHeight: 44).padding(.horizontal, compact ? 12 : 0)
        }
        .disabled(planning)
        .accessibilityIdentifier("return.route")
    }
}

import SwiftUI

/// Wortel van de altijd-open systeemsheet: één `NavigationStack` met zoeken, Welkom, Gebied en secundaire schermen.
struct SheetRootView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack(path: $model.navPath) {
            rootContent
                .navigationTitle(model.activeArea?.n ?? "Skikaart")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(model.activeArea != nil && !model.isSearchActive ? .visible : .hidden, for: .navigationBar)
                .toolbar {
                    if model.activeArea != nil && !model.isSearchActive {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) {
                                model.closeArea()
                            }
                            .accessibilityLabel("Sluit skigebied")
                        }
                    }
                }
                .navigationDestination(for: SheetRoute.self) { route in
                    destinationView(for: route)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    model.navPath = []
                                    model.openSearch()
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                }
                                .accessibilityLabel("Zoeken")
                            }
                        }
                }
        }
        .onChange(of: model.navPath) { _, _ in
            model.onNavPathChanged()
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        VStack(spacing: 0) {
            SheetSearchHeader(model: model)

            if model.isSearchActive {
                SearchResultsList(model: model)
            } else if let area = model.activeArea {
                AreaView(model: model, area: area)
            } else {
                WelcomeView(model: model)
            }
        }
    }

    @ViewBuilder
    private func destinationView(for route: SheetRoute) -> some View {
        switch route {
        case let .run(key):
            if let run = model.runs.first(where: { $0.key == key }) {
                RunPreviewStubView(run: run)
            } else {
                ContentUnavailableView("Piste niet gevonden", systemImage: "figure.skiing.downhill")
            }
        case let .lift(id):
            if let lift = model.lifts.first(where: { $0.id == id }) {
                LiftPreviewStubView(lift: lift)
            } else {
                ContentUnavailableView("Lift niet gevonden", systemImage: "cablecar.fill")
            }
        case let .poi(id):
            if let poi = model.pois.first(where: { $0.id == id }) {
                PoiPreviewStubView(poi: poi)
            } else {
                ContentUnavailableView("Plek niet gevonden", systemImage: "mappin.circle.fill")
            }
        case .route:
            PlaceholderFeatureView(
                title: "Routeplanner",
                symbol: "point.topleft.down.to.point.bottomright.curvepath",
                message: "De routeplanner wordt in de volgende fase geactiveerd."
            )
        case .offline:
            PlaceholderFeatureView(
                title: "Offline bewaren",
                symbol: "arrow.down.circle",
                message: "Offline kaarten bewaren wordt in de volgende fase geactiveerd."
            )
        case .track:
            PlaceholderFeatureView(
                title: "Mijn skidag",
                symbol: "figure.skiing.downhill",
                message: "Skidag-opname wordt in fase 7 geactiveerd."
            )
        case .family:
            PlaceholderFeatureView(
                title: "Familie",
                symbol: "person.2.fill",
                message: "Familie delen wordt in fase 8 geactiveerd."
            )
        }
    }
}

private struct RunPreviewStubView: View {
    let run: RunSummary

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    PisteBadge(
                        label: run.props.ref.isEmpty ? run.props.label : run.props.ref,
                        colorHex: run.colorHex,
                        shape: run.shape,
                        accessibilityText: run.difficultyLabel
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(run.props.name.isEmpty ? run.kindLabel : run.props.name)
                            .font(.headline)
                        Text("\(run.difficultyLabel) · \(Int(run.length.rounded())) m")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(run.props.name.isEmpty ? "Piste \(run.props.ref)" : run.props.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LiftPreviewStubView: View {
    let lift: LiftSummary

    var body: some View {
        List {
            Section {
                LabeledContent("Type", value: lift.typeLabel)
                if let occ = lift.props.occupancy {
                    LabeledContent("Personen", value: "\(occ)")
                }
                if let cap = lift.props.capacity {
                    LabeledContent("Capaciteit", value: "\(cap) p/uur")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(lift.props.name.isEmpty ? lift.typeLabel : lift.props.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PoiPreviewStubView: View {
    let poi: Poi

    var body: some View {
        List {
            Section {
                if let near = poi.near {
                    LabeledContent("Dichtstbij", value: near)
                }
                if let ele = poi.ele {
                    LabeledContent("Hoogte", value: "\(ele) m")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(poi.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PlaceholderFeatureView: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

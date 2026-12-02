import SwiftUI

/// Wortel van de altijd-open systeemsheet: één `NavigationStack` met alle schermen en de 3D-`fullScreenCover`.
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
        .fullScreenCover(item: $model.active3D) { presentation in
            Run3DView(presentation: presentation)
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
                RunDetailView(model: model, run: run)
            } else {
                ContentUnavailableView("Piste niet gevonden", systemImage: "figure.skiing.downhill")
            }
        case let .lift(id):
            if let lift = model.lifts.first(where: { $0.id == id }) {
                LiftDetailView(model: model, lift: lift)
            } else {
                ContentUnavailableView("Lift niet gevonden", systemImage: "cablecar.fill")
            }
        case let .poi(id):
            if let poi = model.pois.first(where: { $0.id == id }) {
                PoiDetailView(model: model, poi: poi)
            } else {
                ContentUnavailableView("Plek niet gevonden", systemImage: "mappin.circle.fill")
            }
        case .route:
            RouteView(model: model)
        case .offline:
            OfflineView(model: model)
        case .track:
            TrackView(model: model)
        case let .family(inviteCode):
            FamilyView(model: model, initialInviteCode: inviteCode)
        }
    }
}

import SwiftUI

/// Inhoud van het aparte iOS 26-zoektabblad (`Tab(role: .search)`): het systeem levert het glazen zoekveld onderaan.
struct SearchTabView: View {
    @Bindable var model: AppModel

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        List {
            if trimmedQuery.isEmpty {
                if let active = model.activeArea {
                    Section("Geopend skigebied") {
                        AreaRowButton(model: model, area: active)
                    }
                }

                let mine = model.myAreas.filter { $0.id != model.activeArea?.id }
                if !mine.isEmpty {
                    Section("Mijn skigebieden") {
                        ForEach(mine) { area in
                            AreaRowButton(model: model, area: area)
                        }
                    }
                }

                let recent = model.recentAreas.filter { $0.id != model.activeArea?.id }
                if !recent.isEmpty {
                    Section("Recent bekeken") {
                        ForEach(recent) { area in
                            AreaRowButton(model: model, area: area)
                        }
                    }
                }

                if !model.nearbyToUserAreas.isEmpty {
                    Section("In de buurt") {
                        ForEach(model.nearbyToUserAreas) { entry in
                            AreaRowButton(model: model, area: entry.area, distanceKm: entry.km)
                        }
                    }
                }

                Section(model.activeArea != nil ? "Skigebieden in de buurt" : "Grootste skigebieden") {
                    if model.isBootstrapping {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Skigebieden laden…")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        let suggestions = model.activeArea != nil ? model.nearbyAreas : Array(model.biggestAreas.prefix(12))
                        ForEach(suggestions) { area in
                            AreaRowButton(model: model, area: area)
                        }
                    }
                }
            } else if model.searchResults.isEmpty {
                ContentUnavailableView.search(text: model.searchQuery)
                    .listRowBackground(Color.clear)
            } else {
                if !model.searchResults.runs.isEmpty {
                    Section("Pistes") {
                        ForEach(model.searchResults.runs) { run in
                            Button {
                                model.selectRun(run)
                            } label: {
                                RunListRow(run: run, skiedRecord: model.skiedRunRecord(run.key))
                            }
                            .tint(.primary)
                            .accessibilityIdentifier("search.run.\(run.props.ref.isEmpty ? run.key : run.props.ref)")
                        }
                    }
                }

                if !model.searchResults.lifts.isEmpty {
                    Section("Liften") {
                        ForEach(model.searchResults.lifts) { lift in
                            Button {
                                model.selectLift(lift)
                            } label: {
                                LiftListRow(lift: lift)
                            }
                            .tint(.primary)
                        }
                    }
                }

                if !model.searchResults.places.isEmpty {
                    Section("Plekken") {
                        ForEach(model.searchResults.places) { poi in
                            Button {
                                model.selectPoi(poi)
                            } label: {
                                PoiListRow(poi: poi)
                            }
                            .tint(.primary)
                            .accessibilityIdentifier("search.poi.\(poi.name)")
                        }
                    }
                }

                if !model.searchResults.areas.isEmpty {
                    Section("Skigebieden") {
                        ForEach(model.searchResults.areas) { area in
                            AreaRowButton(model: model, area: area)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Zoeken")
        .navigationBarTitleDisplayMode(.large)
    }
}

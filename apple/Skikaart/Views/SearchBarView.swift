import SwiftUI

/// Zoekveld bovenin de sheet (inhoudslaag — geen glas op het veld zelf, want het staat al op de glazen sheet).
struct SheetSearchHeader: View {
    @Bindable var model: AppModel
    @FocusState private var isFocused: Bool

    private var prompt: String {
        if model.activeArea != nil {
            return "Zoek piste, lift, hut of plek"
        }
        return model.hasBrowsePois ? "Zoek skigebied, dorp of hut" : "Zoek skigebied of dorp"
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(prompt, text: Binding(
                    get: { model.searchQuery },
                    set: { model.updateSearch(query: $0) }
                ))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
                .accessibilityIdentifier("search.field")
                .onChange(of: isFocused) { _, focused in
                    if focused {
                        model.openSearch()
                    }
                }
                .onChange(of: model.isSearchActive) { _, active in
                    if !active && isFocused {
                        isFocused = false
                    }
                }

                if !model.searchQuery.isEmpty {
                    Button {
                        model.updateSearch(query: "")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wis zoektekst")
                    .accessibilityIdentifier("search.clear")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.secondary.opacity(0.14), in: .capsule)

            if model.isSearchActive {
                Button {
                    isFocused = false
                    model.closeSearch()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Stop met zoeken")
                .accessibilityIdentifier("search.cancel")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.isSearchActive)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

/// Zoekresultaten in de sheet: pistes, liften, plekken en skigebieden.
struct SearchResultsList: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            if model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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
                Section(model.activeArea != nil ? "Skigebieden in de buurt" : "Populaire skigebieden") {
                    let suggestions = model.activeArea != nil ? model.nearbyAreas : Array(model.biggestAreas.prefix(8))
                    ForEach(suggestions) { area in
                        AreaRowButton(model: model, area: area)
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
                                RunListRow(run: run)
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
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.bottom, 24)
    }
}

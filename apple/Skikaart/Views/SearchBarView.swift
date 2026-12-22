import SwiftUI
import UIKit

/// Inhoud van het aparte iOS 26-zoektabblad (`Tab(role: .search)`): het veld blijft ook zichtbaar bij een verticale tabbalk.
struct SearchTabView: View {
    @Bindable var model: AppModel

    @FocusState private var searchFocused: Bool

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(model.searchPrompt, text: Binding(
                get: { model.searchQuery },
                set: { model.updateSearch(query: $0) }
            ))
            .focused($searchFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .onSubmit {
                searchFocused = false
                model.submitSearchOrQuestion()
            }
            .accessibilityIdentifier("search.query")
            if !model.searchQuery.isEmpty {
                Button {
                    model.updateSearch(query: "")
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Zoektekst wissen")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 48)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        content.task(id: model.wantsSearchFocus) {
            guard model.wantsSearchFocus else { return }
            // Wacht tot het vel van de kaart weg is, anders neemt dat de focus terug.
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            searchFocused = true
            model.wantsSearchFocus = false
        }
    }

    private var content: some View {
        List {
            if let canvas = model.genUICanvas {
                MountainGenUICanvasView(
                    model: model,
                    canvas: canvas,
                    onClear: {
                        withAnimation(.snappy) {
                            model.clearMountainGenUI()
                        }
                    },
                    onAction: { action in
                        model.executeGenUIAction(action)
                    }
                )
            } else if model.isAnsweringMountainQuestion {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Bezig met samenstellen…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Wis") {
                            model.clearMountainGenUI()
                        }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier("genui.clearButton")
                    }
                }
            }

            if trimmedQuery.isEmpty {
                if model.genUICanvas == nil && !model.isAnsweringMountainQuestion {
                    if model.activeArea == nil && model.resumeArea == nil && !model.isBootstrapping {
                        Section {
                            Label("Kies je gebied en tik op Download om ook zonder bereik te skiën.", systemImage: "arrow.down.circle")
                                .font(.subheadline)
                        }
                    }
                    let chips = model.quickMountainChips
                    if !chips.isEmpty {
                        Section {
                            MountainQuickChipsRow(chips: chips) { chip in
                                withAnimation(.snappy) {
                                    model.runQuickMountainChip(chip)
                                }
                            }
                        }
                    }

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
                }
            } else {
                if model.genUICanvas == nil && !model.isAnsweringMountainQuestion && model.canAskCurrentSearchQuery {
                    Section {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            withAnimation(.snappy) {
                                model.askMountain(trimmedQuery)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mountain.2.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 28, height: 28)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Vraag de berg")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("“\(trimmedQuery)”")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 2)
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("genui.askQueryButton")
                    }
                }

                if model.searchResults.isEmpty && model.genUICanvas == nil && !model.isAnsweringMountainQuestion {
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
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Zoeken")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) { searchField }
        .onDisappear { searchFocused = false }
    }
}

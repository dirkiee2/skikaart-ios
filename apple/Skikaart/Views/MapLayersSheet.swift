import SwiftUI

/// Kaartlagen-sheet (#1): weergave (Automatisch / Licht / Donker), icoonfilters op de kaart en eigen pistes/spoor.
struct MapLayersSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(
                        "Weergave",
                        selection: Binding(
                            get: { model.appearanceMode },
                            set: { model.setAppearanceMode($0) }
                        )
                    ) {
                        ForEach(MapAppearanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("layers.appearancePicker")
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Kaartthema")
                } footer: {
                    Text("Kies Licht voor hoog contrast in felle zon op de piste, of Donker voor 's avonds.")
                }

                Section {
                    Toggle(
                        isOn: Binding(
                            get: { model.showFoodPois },
                            set: { model.setPoiLayerVisibility(food: $0) }
                        )
                    ) {
                        Label("Eten & drinken", systemImage: "fork.knife")
                    }
                    .accessibilityIdentifier("layers.toggleFood")

                    Toggle(
                        isOn: Binding(
                            get: { model.showViewPois },
                            set: { model.setPoiLayerVisibility(views: $0) }
                        )
                    ) {
                        Label("Uitzicht & toppen", systemImage: "binoculars.fill")
                    }
                    .accessibilityIdentifier("layers.toggleViews")

                    Toggle(
                        isOn: Binding(
                            get: { model.showPracticalPois },
                            set: { model.setPoiLayerVisibility(practical: $0) }
                        )
                    ) {
                        Label("WC & EHBO", systemImage: "cross.case.fill")
                    }
                    .accessibilityIdentifier("layers.togglePractical")

                    Toggle(
                        isOn: Binding(
                            get: { model.showServicePois },
                            set: { model.setPoiLayerVisibility(services: $0) }
                        )
                    ) {
                        Label("Parkeren & verhuur", systemImage: "parkingsign.circle.fill")
                    }
                    .accessibilityIdentifier("layers.toggleServices")
                } header: {
                    Text("Icoontjes op de kaart")
                } footer: {
                    Text("Verborgen plekken blijven altijd vindbaar via het tabblad Zoeken.")
                }

                Section("Mijn pistes & spoor") {
                    Toggle(
                        isOn: Binding(
                            get: { model.showSkiedRunsOnMap },
                            set: { model.setShowSkiedRunsOnMap($0) }
                        )
                    ) {
                        Label("Geskiede pistes markeren", systemImage: "checkmark.circle.fill")
                    }
                    .accessibilityIdentifier("layers.toggleSkiedRuns")

                    if model.track.points.count >= 2 || model.track.livePoints.count >= 2 || model.showTrackOnMap || model.track.isRecording {
                        Toggle(
                            isOn: Binding(
                                get: { model.showTrackOnMap },
                                set: { model.setShowTrackOnMap($0) }
                            )
                        ) {
                            Label("GPS-spoor op kaart tonen", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        }
                        .accessibilityIdentifier("layers.toggleTrack")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .navigationTitle("Kaartlagen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .accessibilityLabel("Sluit kaartlagen")
                    .accessibilityIdentifier("layers.closeButton")
                }
            }
        }
    }
}

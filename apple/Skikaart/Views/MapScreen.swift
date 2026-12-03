import SwiftUI

/// Hoofdscherm: schermvullende MapLibre-kaart, zwevende Liquid Glass-knoppen rechtsboven en altijd-open systeemsheet.
struct MapScreen: View {
    @State private var model = AppModel()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    let launchTarget: String?

    var body: some View {
        GeometryReader { proxy in
            let bottomInset = model.detentKind.estimatedBottomInset(screenHeight: proxy.size.height)

            ZStack(alignment: .topTrailing) {
                if !model.mapStyleJSON.isEmpty {
                    SkiMapView(
                        styleJSON: model.mapStyleJSON,
                        styleRevision: model.mapStyleRevision,
                        sources: model.mapSources,
                        selectedKey: model.selectedKey,
                        colorFilterHex: model.colorFilterHex,
                        showUserLocation: model.location.showsUserLocation || model.track.isRecording,
                        isPickingRoutePoint: model.routeDraft.mapPickActive,
                        sheetBottomInset: bottomInset,
                        cameraCommand: model.cameraCommand,
                        onPick: { pick in
                            model.handleMapPick(pick)
                        },
                        onEmptyTap: { lon, lat in
                            model.handleMapTap(lon: lon, lat: lat)
                        },
                        onViewportChange: { viewport in
                            model.handleViewportChange(viewport)
                        }
                    )
                    .ignoresSafeArea()
                } else {
                    SkikaartColor.snow
                        .ignoresSafeArea()
                }

                // In donkere modus verduisteren we de kaart onder de glazen sheet (niet de sheet zelf),
                // zodat tekst op de glazen sheet boven de heldere sneeuwkaart altijd leesbaar blijft (§5.4).
                if colorScheme == .dark {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.40)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(proxy.size.height, bottomInset + 80))
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                MapControlsView(
                    isTracking: model.track.isRecording,
                    familyCount: model.family.activeMapMemberCount,
                    hasActiveArea: model.activeArea != nil,
                    onTrack: { model.openTrack() },
                    onFamily: { model.openFamily() },
                    onLocate: {
                        Task { await model.locateUser() }
                    },
                    onRecenterArea: {
                        withAnimation {
                            model.recenterOnActiveArea()
                        }
                    },
                    on3D: {
                        model.openMap3D()
                    }
                )
                .padding(.top, 8)
                .padding(.trailing, 12)
            }
            .sheet(isPresented: .constant(true)) {
                SheetRootView(model: model)
                    .presentationDetents(
                        [.height(152), .medium, .large],
                        selection: $model.sheetDetent
                    )
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled()
            }
        }
        .task {
            await model.bootstrap(initialTarget: launchTarget)
        }
        .onChange(of: launchTarget) { _, newTarget in
            guard let newTarget, !newTarget.isEmpty else { return }
            Task {
                await model.handleDeepLink(newTarget)
            }
        }
        .onChange(of: model.family.familyGeoJSON) { _, _ in
            model.syncFamilyOverlay()
        }
        .onChange(of: scenePhase) { _, phase in
            let active = (phase == .active)
            model.family.setSceneActive(active)
            if active {
                Task { await model.track.loadDay(model.track.selectedDate) }
            }
        }
    }
}

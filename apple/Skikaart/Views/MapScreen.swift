import SwiftUI

/// Kaarttab: schermvullende MapLibre-kaart, opgeruimde Liquid Glass-knoppen rechtsboven en contextuele gebiedssheet.
struct MapScreen: View {
    @Bindable var model: AppModel
    @Namespace private var mapBannerNamespace

    var body: some View {
        GeometryReader { proxy in
            let bottomInset: CGFloat = model.isMapSheetPresented
                ? model.detentKind.estimatedBottomInset(screenHeight: proxy.size.height)
                : (model.track.isRecording ? 148 : 96)

            ZStack(alignment: .topTrailing) {
                if !model.mapStyleJSON.isEmpty {
                    SkiMapView(
                        styleJSON: model.mapStyleJSON,
                        styleRevision: model.mapStyleRevision,
                        isDarkMode: model.isDarkMode,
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

                // In donkere modus dempen we de onderste kaartstrook licht onder de glazen sheet of tabbalk,
                // zodat tekst boven felle pistelijnen altijd scherp blijft (§5.4).
                if model.isDarkMode {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.32)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(proxy.size.height, bottomInset + 56))
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // Zwevende glazen pil linksboven om het geminimaliseerde gebiedsoverzicht met 1 tik terug te halen.
                if let area = model.activeArea, !model.isMapSheetPresented {
                    HStack {
                        GlassEffectContainer {
                            Button {
                                model.sheetDetent = .medium
                                model.isMapSheetPresented = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "mountain.2.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                    Text(area.n)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Image(systemName: "chevron.up")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("areaPill", in: mapBannerNamespace)
                            .glassEffectTransition(.materialize)
                            .accessibilityLabel("Toon overzicht van \(area.n)")
                            .accessibilityIdentifier("map.reopenAreaPill")
                        }
                        Spacer(minLength: 64)
                    }
                    .padding(.top, 10)
                    .padding(.leading, 12)
                }

                MapControlsView(
                    hasCustomLayers: hasCustomLayerSettings,
                    hasActiveArea: model.activeArea != nil,
                    onLayers: {
                        model.activeMapSheet = .layers
                    },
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
            .sheet(item: $model.activeMapSheet) { sheet in
                switch sheet {
                case .area:
                    SheetRootView(model: model)
                        .presentationDetents(
                            [.height(152), .medium, .large],
                            selection: $model.sheetDetent
                        )
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                        .presentationDragIndicator(.visible)
                case .layers:
                    MapLayersSheet(model: model)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
        }
    }

    private var hasCustomLayerSettings: Bool {
        model.appearanceMode != .automatic
            || !model.showFoodPois
            || !model.showViewPois
            || !model.showPracticalPois
            || !model.showServicePois
            || !model.showSkiedRunsOnMap
            || model.showTrackOnMap
    }
}

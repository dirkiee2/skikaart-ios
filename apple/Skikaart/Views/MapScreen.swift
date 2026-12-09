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

            ZStack {
                SkiMapView(
                    styleJSON: model.mapStyleJSON,
                    styleRevision: model.mapStyleRevision,
                    isDarkMode: model.isDarkMode,
                    sources: model.mapSources,
                    selectedKey: model.selectedKey,
                    runEmphasis: RunEmphasis(colorHex: model.colorFilterHex, focusSelKey: model.runFillFocusSelKey),
                    runFill: model.runFill,
                    anchor: model.runPickerAnchor,
                    anchorCoordinate: model.runFillStart,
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
            }
            .overlay(alignment: .topLeading) {
                GlassEffectContainer(spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        // Zwevende glazen pil linksboven om het geminimaliseerde gebiedsoverzicht met 1 tik terug te halen.
                        if let area = model.activeArea, !model.isMapSheetPresented {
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
                                .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .contentShape(.capsule)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("areaPill", in: mapBannerNamespace)
                            .glassEffectTransition(.materialize)
                            .accessibilityLabel("Toon overzicht van \(area.n)")
                            .accessibilityIdentifier("map.reopenAreaPill")
                        }

                        // Glazen spoorbanner wanneer een opgenomen skidag op de kaart wordt bekeken.
                        if let viewingDate = model.viewingTrackDate,
                           model.showTrackOnMap,
                           !model.track.isRecording,
                           !model.isMapSheetPresented {
                            HStack(spacing: 8) {
                                Button {
                                    model.openTrack()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                        Text(SkiDayDateFormatter.shortDate(viewingDate))
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Terug naar skidag \(SkiDayDateFormatter.shortDate(viewingDate))")

                                Divider()
                                    .frame(height: 14)

                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    model.toggleMapTrackColorMode()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: model.mapTrackColorMode.systemImage)
                                            .font(.caption2.weight(.semibold))
                                        Text(model.mapTrackColorMode.shortLabel)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(model.mapTrackColorMode == .speed ? Color.orange : Color.accentColor)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Wissel spoorweergave: nu \(model.mapTrackColorMode.label)")
                                .accessibilityIdentifier("map.dayTrackModeButton")

                                Button {
                                    model.closeRecordedDayOnMap()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Verberg dagspoor van kaart")
                                .accessibilityIdentifier("map.closeDayTrackButton")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("dayTrackPill", in: mapBannerNamespace)
                            .glassEffectTransition(.materialize)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.leading, 12)
                .padding(.trailing, 76)
            }
            .overlay(alignment: .topTrailing) {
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

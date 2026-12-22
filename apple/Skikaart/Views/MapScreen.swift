import SwiftUI

/// Kaarttab: schermvullende MapLibre-kaart, opgeruimde Liquid Glass-knoppen rechtsboven en contextuele gebiedssheet.
struct MapScreen: View {
    @Bindable var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var mapBannerNamespace
    /// Hoogte van de dagspoor-pil; elke knop erin is zo hoog, zodat geen tik naar de kaart valt.
    private static let dayTrackPillHeight: CGFloat = 48
    /// Hoogte van de carrousel-overlay (kaartjes + ✕); 172 tot de eerste meting.
    @State private var pickerOverlayHeight: CGFloat = 172
    /// Frame van de kaartknoppen in schermcoördinaten, zodat het label bij de start ze ontwijkt.
    @State private var controlsFrame: CGRect = .zero
    /// Frame van de pillen linksboven in schermcoördinaten; de camerapassing houdt er rekening mee.
    @State private var pillsFrame: CGRect = .zero

    var body: some View {
        GeometryReader { proxy in
            let baseInset: CGFloat = model.track.isRecording ? 148 : 96
            let bottomInset: CGFloat = model.isMapSheetPresented
                ? model.detentKind.estimatedBottomInset(screenHeight: proxy.size.height)
                : (model.isRunPickerVisible ? baseInset + pickerOverlayHeight : baseInset)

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
                    cameraTopInset: model.isRunPickerVisible ? max(200, pillsFrame.maxY + RunCalloutPlacement.gap + 56) : 68,
                    cameraCommand: model.cameraCommand,
                    onPick: { pick in
                        model.handleMapPick(pick)
                    },
                    onEmptyTap: { lon, lat in
                        if model.isRunPickerVisible, !model.routeDraft.mapPickActive {
                            model.closeRunPicker()
                        } else {
                            model.handleMapTap(lon: lon, lat: lat)
                        }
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
                GlassEffectContainer(spacing: 4) {
                    VStack(alignment: .leading, spacing: 8) {
                        if !model.isMapSheetPresented, !model.isRunPickerVisible, model.viewingTrackDate == nil {
                            if model.activeArea == nil {
                                startButton
                            } else if let area = model.activeArea {
                                ReturnPointControl(model: model, areaID: area.id, compact: true).id(area.id)
                            }
                            if let meet = model.family.state?.meet, meet.isToday {
                                Button {
                                    model.focusMapPoint(lon: meet.lon, lat: meet.lat, zoom: 15)
                                } label: {
                                    Label("\(meet.time) · \(meet.name)", systemImage: "person.2.fill")
                                        .lineLimit(1)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(minHeight: 44)
                                        .padding(.horizontal, 12)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: .capsule)
                                .accessibilityIdentifier("map.meeting")
                            }
                        }

                        // Gebieds- en weerpil: naast elkaar, anders onder elkaar.
                        if !model.isMapSheetPresented, model.activeArea != nil || model.activeWeather != nil {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .top, spacing: 8) {
                                    areaPill
                                    weatherPill
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    areaPill
                                    weatherPill
                                }
                            }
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
                                    .frame(minHeight: Self.dayTrackPillHeight)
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
                                    .frame(minHeight: Self.dayTrackPillHeight)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Wissel spoorweergave: nu \(model.mapTrackColorMode.label)")
                                .accessibilityIdentifier("map.dayTrackModeButton")

                                Button {
                                    model.closeRecordedDayOnMap()
                                } label: {
                                    // Het symbool is klein: een vlak van 48 pt voorkomt dat een tik
                                    // ernaast naar de kaart valt (en die bij twee tikken inzoomt).
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .frame(width: Self.dayTrackPillHeight, height: Self.dayTrackPillHeight)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Verberg dagspoor van kaart")
                                .accessibilityIdentifier("map.closeDayTrackButton")
                            }
                            .padding(.leading, 12)
                            .padding(.trailing, 4)
                            .contentShape(.capsule)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("dayTrackPill", in: mapBannerNamespace)
                            .glassEffectTransition(.materialize)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.leading, 12)
                .padding(.trailing, 76)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pillsFrame = $0 }
            }
            .overlay(alignment: .topTrailing) {
                MapControlsView(
                    hasCustomLayers: hasCustomLayerSettings,
                    hasActiveArea: model.activeArea != nil,
                    onLayers: {
                        model.activeMapSheet = .layers
                    },
                    onSafety: { model.activeMapSheet = .safety },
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
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { controlsFrame = $0 }
            }
            .overlay {
                if model.isRunPickerVisible,
                   let picker = model.runPicker,
                   model.runHighlightKey == picker.selectedKey,
                   let run = model.runs.first(where: { $0.key == picker.selectedKey }) {
                    RunPickerCallout(
                        run: run,
                        startAltitude: model.runProfiles.cached(run.key).flatMap {
                            RunFillGeometry.startAltitude(series: $0.series, isArea: run.props.isArea)
                        },
                        anchor: model.runPickerAnchor,
                        avoid: controlsFrame
                    )
                }
            }
            .overlay(alignment: .bottom) {
                RunPickerCarousel(model: model)
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if model.isRunPickerVisible, height > 0 { pickerOverlayHeight = height }
                    }
            }
            .sheet(item: sheetBinding) { sheet in
                switch sheet {
                case .area:
                    SheetRootView(model: model)
                        .presentationDetents(
                            typeSize.isAccessibilitySize ? [.large] : [.height(152), .medium, .large],
                            selection: Binding(
                                get: { typeSize.isAccessibilitySize ? .large : model.sheetDetent },
                                set: { model.userChangedSheetDetent($0) }
                            )
                        )
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                        .presentationDragIndicator(.visible)
                case .safety:
                    MountainSafetyView(location: model.location, areas: model.areas, mapSpot: model.safetySpot)
                case .layers:
                    MapLayersSheet(model: model)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
        }
    }

    /// Snel verder in het laatst geopende gebied of zoeken vanaf de eerste start.
    private var startButton: some View {
        let recent = model.resumeArea
        return Button {
            if let recent { model.openArea(recent) } else { model.openSearch() }
        } label: {
            HStack(spacing: 10) {
                if recent != nil {
                    Image(systemName: "mountain.2.fill").foregroundStyle(Color.accentColor)
                } else {
                    AlpenpisteMark().frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(recent?.n ?? "Skikaart")
                        .font(.headline)
                        .lineLimit(2)
                    if let recent {
                        let record = model.offline.record(for: recent.id)
                        Label(record?.isFull == true ? "Offline beschikbaar" : (record?.isPartial == true ? "Deels offline" : "Verder in dit gebied"),
                              systemImage: record?.isFull == true ? "checkmark.circle.fill" : (record?.isPartial == true ? "exclamationmark.triangle.fill" : "arrow.right"))
                            .font(.footnote.weight(.medium))
                            .lineLimit(2)
                    } else {
                        Text("Zoek je skigebied").font(.subheadline)
                    }
                }
                if recent == nil {
                    Image(systemName: "magnifyingglass").font(.headline)
                }
            }
            .foregroundStyle(.primary)
            .padding(.vertical, 9)
            .padding(.leading, recent == nil ? 10 : 16)
            .padding(.trailing, 16)
            .frame(minHeight: 54)
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
        .accessibilityIdentifier("map.quickStart")
    }

    @ViewBuilder
    private var areaPill: some View {
        if let area = model.activeArea {
            let subtitle = MapPillText.areaSubtitle(runCount: model.runs.count)
            Button {
                model.openAreaOverviewFromPill()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "mountain.2.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(area.n)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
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
            .accessibilityLabel("Toon overzicht van \(area.n), \(subtitle)")
            .accessibilityIdentifier("map.reopenAreaPill")
        }
    }

    /// Weer op de top: symbool, temperatuur en tophoogte. Een tik opent het weer in de sheet.
    @ViewBuilder
    private var weatherPill: some View {
        if let weather = model.activeWeather {
            let temperature = MapPillText.temperature(weather.summit.temperatureC)
            let condition = WMOWeather.label(for: weather.summit.weatherCode)
            let subtitle = MapPillText.weatherSubtitle(summitElevation: weather.summitElevation)
            Button {
                model.openWeather()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: WMOWeather.symbolName(for: weather.summit.weatherCode))
                        .symbolRenderingMode(.multicolor)
                        .font(.subheadline)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(temperature)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if weather.isStale {
                            Text("Ouder weer").font(.caption)
                        } else if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("weatherPill", in: mapBannerNamespace)
            .glassEffectTransition(.materialize)
            .accessibilityLabel(subtitle.map { "Weer op de top: \(condition), \(temperature), \($0)" } ?? "Weer op de top: \(condition), \(temperature)")
            .accessibilityIdentifier("map.weatherPill")
        }
    }

    /// Wegvegen van de gebiedssheet moet `mapSheetSwipedAway()` bereiken zolang `activeMapSheet` nog `.area` is;
    /// nooit eerst nil zetten, anders gaat de overgang van pistedetails naar de pistekiezer stuk.
    private var sheetBinding: Binding<AppModel.MapSheetKind?> {
        Binding(
            get: { model.activeMapSheet },
            set: { new in
                if new == nil, model.activeMapSheet == .area {
                    model.mapSheetSwipedAway()
                } else {
                    model.activeMapSheet = new
                }
            }
        )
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

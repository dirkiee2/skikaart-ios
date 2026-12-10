import CoreLocation
import MapLibre
import os
import SwiftUI
import UIKit

public enum MapPick: Sendable, Equatable {
    case run(area: String, group: String)
    case lift(area: String, id: String)
    case area(id: String)
    case poi(area: String, id: String)
    case cluster(lon: Double, lat: Double)
}

/// Huidig kaartbeeld, gemeld na elke camerabeweging (voor pistes zonder geopend gebied en de 3D-kaart).
public struct MapViewport: Sendable, Equatable {
    public let lon: Double
    public let lat: Double
    public let zoom: Double
    public let bearing: Double
    public let pitch: Double
    /// Zichtbaar gebied als [west, zuid, oost, noord].
    public let bounds: [Double]
}

public enum CameraCommandKind: Sendable, Equatable {
    case fitBounds([Double], animated: Bool)
    case flyTo(lon: Double, lat: Double, zoom: Double, animated: Bool)
}

public struct CameraCommand: Sendable, Equatable {
    public let id: Int
    public let kind: CameraCommandKind

    public init(id: Int, kind: CameraCommandKind) {
        self.id = id
        self.kind = kind
    }
}

public struct MapSourcesSnapshot: Sendable, Equatable {
    public static let emptyGeoJSON = #"{"type":"FeatureCollection","features":[]}"#

    public var worldAreasJSON: String = emptyGeoJSON
    public var worldRev: Int = 0

    public var runsJSON: String = emptyGeoJSON
    public var liftsJSON: String = emptyGeoJSON
    public var stationsJSON: String = emptyGeoJSON
    public var areaRev: Int = 0

    public var skiedRunsJSON: String = emptyGeoJSON
    public var skiedRunsRev: Int = 0

    public var placesJSON: String = emptyGeoJSON
    public var placesRev: Int = 0

    public var trackJSON: String = emptyGeoJSON
    public var trackRev: Int = 0

    public var routeLinesJSON: String = emptyGeoJSON
    public var routePointsJSON: String = emptyGeoJSON
    public var routeRev: Int = 0

    public var familyJSON: String = emptyGeoJSON
    public var familyRev: Int = 0

    public var cursorJSON: String = emptyGeoJSON
    public var cursorRev: Int = 0
}

/// Subclass van `MLNMapView` die meldt zodra de weergave echte afmetingen heeft,
/// zodat initiële `fitBounds`-commando's nooit tegen `.zero`-bounds worden uitgevoerd.
final class SkikaartMLNMapView: MLNMapView {
    var onLayoutReady: (() -> Void)?
    private var lastLayoutSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 50, bounds.height > 50, bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            onLayoutReady?()
        }
    }
}

/// Native MapLibre iOS-kaart met de gedeelde winterstijl uit `SkiCore`, clustering, selectiegloed en kleurfilter.
struct SkiMapView: UIViewRepresentable {
    let styleJSON: String
    let styleRevision: Int
    let isDarkMode: Bool
    let sources: MapSourcesSnapshot
    let selectedKey: String?
    let runEmphasis: RunEmphasis
    let runFill: RunFillController
    let anchor: RunPickerAnchor
    let anchorCoordinate: [Double]?
    let showUserLocation: Bool
    let isPickingRoutePoint: Bool
    let sheetBottomInset: CGFloat
    let cameraTopInset: CGFloat
    let cameraCommand: CameraCommand?
    let onPick: (MapPick) -> Void
    let onEmptyTap: (Double, Double) -> Void
    let onViewportChange: (MapViewport) -> Void

    private static let logger = Logger(subsystem: "nl.skikaart.app", category: "Map")

    private static func placeholderStyleJSON(dark: Bool) -> String {
        let bg = dark ? "#121822" : "#f2f5fa"
        return #"{"version":8,"sources":{},"layers":[{"id":"bg","type":"background","paint":{"background-color":"\#(bg)"}}]}"#
    }

    static func writeStyleFile(_ json: String, revision: Int) -> URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let dir = (docs ?? FileManager.default.temporaryDirectory).appendingPathComponent("skikaart", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("style-live-\(revision).json")
        guard let data = json.data(using: .utf8) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            logger.error("Kon kaartstijl niet wegschrijven: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator(onPick: onPick, onEmptyTap: onEmptyTap, onViewportChange: onViewportChange)
        runFill.sink = coordinator
        return coordinator
    }

    func makeUIView(context: Context) -> SkikaartMLNMapView {
        let mapView = SkikaartMLNMapView(frame: .zero)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.backgroundColor = isDarkMode
            ? UIColor(red: 18 / 255, green: 24 / 255, blue: 34 / 255, alpha: 1)
            : UIColor(SkikaartColor.snow)
        // Delegate altijd instellen VOOR het laden van de stijl zodat `didFinishLoadingStyle` altijd aankomt.
        mapView.delegate = context.coordinator
        mapView.logoView.isHidden = true
        mapView.attributionButton.isHidden = false
        mapView.attributionButtonPosition = .bottomLeft
        mapView.attributionButtonMargins = CGPoint(x: 10, y: max(10, sheetBottomInset))
        mapView.compassView.compassVisibility = .adaptive
        mapView.compassViewPosition = .topLeft
        mapView.compassViewMargins = CGPoint(x: 12, y: 12)
        mapView.maximumZoomLevel = 17.5
        mapView.showsUserLocation = showUserLocation
        mapView.isPitchEnabled = true
        mapView.setCenter(CLLocationCoordinate2D(latitude: 46.6, longitude: 10.5), zoomLevel: 5.2, animated: false)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        for existing in mapView.gestureRecognizers ?? [] {
            if let dbl = existing as? UITapGestureRecognizer, dbl.numberOfTapsRequired == 2 {
                tap.require(toFail: dbl)
            }
        }
        mapView.addGestureRecognizer(tap)

        let coordinator = context.coordinator
        coordinator.isDarkMode = isDarkMode
        coordinator.pendingSources = sources
        coordinator.pendingSelectedKey = selectedKey
        coordinator.pendingRunEmphasis = runEmphasis
        coordinator.pendingCameraCommand = cameraCommand
        coordinator.sheetBottomInset = sheetBottomInset
        coordinator.cameraTopInset = cameraTopInset

        mapView.onLayoutReady = { [weak mapView, weak coordinator] in
            guard let mapView, let coordinator, coordinator.hasRealStyle else { return }
            if !coordinator.styleReady, let style = mapView.style {
                coordinator.handleStyleLoaded(style, mapView: mapView)
            } else if coordinator.styleReady {
                coordinator.applyPendingCamera(mapView: mapView)
            }
        }

        if !styleJSON.isEmpty {
            coordinator.hasRealStyle = true
            coordinator.loadedStyleRevision = styleRevision
            if let styleURL = Self.writeStyleFile(styleJSON, revision: styleRevision) {
                mapView.styleURL = styleURL
            } else {
                mapView.styleJSON = styleJSON
            }
        } else {
            coordinator.hasRealStyle = false
            coordinator.loadedStyleRevision = -1
            mapView.styleJSON = Self.placeholderStyleJSON(dark: isDarkMode)
        }

        return mapView
    }

    func updateUIView(_ mapView: SkikaartMLNMapView, context: Context) {
        let c = context.coordinator
        runFill.sink = c
        c.onPick = onPick
        c.onEmptyTap = onEmptyTap
        c.onViewportChange = onViewportChange
        c.isPickingRoutePoint = isPickingRoutePoint
        c.isDarkMode = isDarkMode
        c.sheetBottomInset = sheetBottomInset
        c.cameraTopInset = cameraTopInset
        c.setAnchor(anchor, coordinate: anchorCoordinate, mapView: mapView)

        if mapView.showsUserLocation != showUserLocation {
            mapView.showsUserLocation = showUserLocation
        }

        let targetMargin = CGPoint(x: 10, y: max(10, sheetBottomInset))
        if abs(mapView.attributionButtonMargins.y - targetMargin.y) > 0.5 {
            mapView.attributionButtonMargins = targetMargin
        }

        guard !styleJSON.isEmpty else { return }

        if !c.hasRealStyle || c.loadedStyleRevision != styleRevision {
            c.hasRealStyle = true
            c.loadedStyleRevision = styleRevision
            c.styleReady = false
            c.appliedWorldRev = -1
            c.appliedAreaRev = -1
            c.appliedSkiedRunsRev = -1
            c.appliedPlacesRev = -1
            c.appliedTrackRev = -1
            c.appliedRouteRev = -1
            c.appliedFamilyRev = -1
            c.appliedCursorRev = -1
            c.pendingSources = sources
            c.pendingSelectedKey = selectedKey
            c.pendingRunEmphasis = runEmphasis
            c.pendingCameraCommand = cameraCommand
            if let styleURL = Self.writeStyleFile(styleJSON, revision: styleRevision) {
                mapView.styleURL = styleURL
            } else {
                mapView.styleJSON = styleJSON
            }
            return
        }

        c.pendingSources = sources
        c.pendingSelectedKey = selectedKey
        c.pendingRunEmphasis = runEmphasis
        if let cmd = cameraCommand, cmd.id != c.appliedCameraCommandId {
            c.pendingCameraCommand = cmd
        }

        if !c.styleReady, let style = mapView.style {
            c.handleStyleLoaded(style, mapView: mapView)
            return
        }

        if c.styleReady, let style = mapView.style {
            c.syncSources(style: style)
            c.applySelectionIfNeeded(style: style)
            c.applyRunEmphasisIfNeeded(style: style)
            c.applyPendingCamera(mapView: mapView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate, RunFillSink {
        var onPick: (MapPick) -> Void
        var onEmptyTap: (Double, Double) -> Void
        var onViewportChange: (MapViewport) -> Void
        var isPickingRoutePoint = false
        var isDarkMode = false

        var hasRealStyle = false
        var loadedStyleRevision = -1
        var styleReady = false
        var sheetBottomInset: CGFloat = 170
        var cameraTopInset: CGFloat = 68

        var pendingSources = MapSourcesSnapshot()
        var appliedWorldRev = -1
        var appliedAreaRev = -1
        var appliedSkiedRunsRev = -1
        var appliedPlacesRev = -1
        var appliedTrackRev = -1
        var appliedRouteRev = -1
        var appliedFamilyRev = -1
        var appliedCursorRev = -1

        var pendingSelectedKey: String?
        var appliedSelectedKey: String? = "__uninitialized__"

        var pendingRunEmphasis = RunEmphasis()
        var appliedRunEmphasis: RunEmphasis? = nil

        var pendingCameraCommand: CameraCommand?
        var appliedCameraCommandId = -1

        /// Laatste vulling-JSON, opnieuw gezet na een stijlherlaad (de bron is dan weer leeg).
        private var lastRunFillJSON = RunFillGeometry.emptyGeoJSON
        weak var runFillMapView: MLNMapView?

        private var anchor: RunPickerAnchor?
        private var anchorCoordinate: [Double]?

        func setAnchor(_ anchor: RunPickerAnchor, coordinate: [Double]?, mapView: MLNMapView) {
            guard self.anchor !== anchor || anchorCoordinate != coordinate else { return }
            self.anchor = anchor
            self.anchorCoordinate = coordinate
            // Niet binnen de lopende SwiftUI-update schrijven (deze functie komt uit `updateUIView`).
            Task { @MainActor [weak self, weak mapView] in
                guard let mapView else { return }
                self?.projectAnchor(mapView)
            }
        }

        /// Projecteert de startcoördinaat naar een schermpunt; schrijft alleen bij een echte wijziging.
        func projectAnchor(_ mapView: MLNMapView) {
            guard let anchor else { return }
            var point: CGPoint?
            if let c = anchorCoordinate, c.count >= 2 {
                point = mapView.convert(CLLocationCoordinate2D(latitude: c[1], longitude: c[0]), toPointTo: mapView)
            }
            if anchor.startPoint != point { anchor.startPoint = point }
        }

        @objc(mapViewRegionIsChanging:)
        nonisolated func mapViewRegionIsChanging(_ mapView: MLNMapView) {
            MainActor.assumeIsolated {
                self.projectAnchor(mapView)
            }
        }

        func showRunFill(geoJSON: String) {
            lastRunFillJSON = geoJSON
            guard styleReady, let style = runFillMapView?.style else { return }
            setShape(geoJSON, on: "run-fill", in: style)
        }

        init(
            onPick: @escaping (MapPick) -> Void,
            onEmptyTap: @escaping (Double, Double) -> Void,
            onViewportChange: @escaping (MapViewport) -> Void
        ) {
            self.onPick = onPick
            self.onEmptyTap = onEmptyTap
            self.onViewportChange = onViewportChange
        }

        @objc(mapView:regionDidChangeAnimated:)
        nonisolated func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
            MainActor.assumeIsolated {
                self.reportViewport(mapView)
                self.projectAnchor(mapView)
            }
        }

        func reportViewport(_ mapView: MLNMapView) {
            guard mapView.bounds.width > 50, mapView.bounds.height > 50 else { return }
            let visible = mapView.visibleCoordinateBounds
            let center = mapView.centerCoordinate
            let viewport = MapViewport(
                lon: center.longitude,
                lat: center.latitude,
                zoom: mapView.zoomLevel,
                bearing: mapView.direction,
                pitch: Double(mapView.camera.pitch),
                bounds: [visible.sw.longitude, visible.sw.latitude, visible.ne.longitude, visible.ne.latitude]
            )
            // Altijd buiten de lopende SwiftUI-update melden (deze functie kan vanuit `updateUIView` komen).
            Task { @MainActor [weak self] in
                self?.onViewportChange(viewport)
            }
        }

        @objc(mapView:didFinishLoadingStyle:)
        nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            nonisolated(unsafe) let loadedStyle = style
            MainActor.assumeIsolated {
                self.handleStyleLoaded(loadedStyle, mapView: mapView)
            }
        }

        @objc(mapViewDidFinishLoadingMap:)
        nonisolated func mapViewDidFinishLoadingMap(_ mapView: MLNMapView) {
            MainActor.assumeIsolated {
                if !self.styleReady, let style = mapView.style {
                    self.handleStyleLoaded(style, mapView: mapView)
                } else {
                    self.applyPendingCamera(mapView: mapView)
                }
            }
        }

        func handleStyleLoaded(_ style: MLNStyle, mapView: MLNMapView) {
            guard hasRealStyle, style.source(withIdentifier: "world-areas") != nil else { return }
            style.setImage(PoiMapIcons.liftArrowImage(dark: isDarkMode), forName: "lift-arrow")
            for kind in PoiMapIcons.kinds {
                style.setImage(PoiMapIcons.image(for: kind, dark: isDarkMode), forName: "poi-\(kind)")
            }
            self.styleReady = true
            self.appliedWorldRev = -1
            self.appliedAreaRev = -1
            self.appliedSkiedRunsRev = -1
            self.appliedPlacesRev = -1
            self.appliedTrackRev = -1
            self.appliedRouteRev = -1
            self.appliedFamilyRev = -1
            self.appliedCursorRev = -1
            self.appliedSelectedKey = "__uninitialized__"
            self.appliedRunEmphasis = nil
            self.syncSources(style: style)
            self.applySelectionIfNeeded(style: style)
            self.applyRunEmphasisIfNeeded(style: style)
            self.runFillMapView = mapView
            self.setShape(self.lastRunFillJSON, on: "run-fill", in: style)
            self.applyPendingCamera(mapView: mapView)
            self.reportViewport(mapView)
        }

        func syncSources(style: MLNStyle) {
            let s = pendingSources
            if appliedWorldRev != s.worldRev {
                appliedWorldRev = s.worldRev
                setShape(s.worldAreasJSON, on: "world-areas", in: style)
            }
            if appliedAreaRev != s.areaRev {
                appliedAreaRev = s.areaRev
                setShape(s.runsJSON, on: "runs", in: style)
                setShape(s.liftsJSON, on: "lifts", in: style)
                setShape(s.stationsJSON, on: "stations", in: style)
            }
            if appliedSkiedRunsRev != s.skiedRunsRev {
                appliedSkiedRunsRev = s.skiedRunsRev
                setShape(s.skiedRunsJSON, on: "skied-runs", in: style)
            }
            if appliedPlacesRev != s.placesRev {
                appliedPlacesRev = s.placesRev
                setShape(s.placesJSON, on: "places", in: style)
            }
            if appliedTrackRev != s.trackRev {
                appliedTrackRev = s.trackRev
                setShape(s.trackJSON, on: "track", in: style)
            }
            if appliedRouteRev != s.routeRev {
                appliedRouteRev = s.routeRev
                setShape(s.routeLinesJSON, on: "route-lines", in: style)
                setShape(s.routePointsJSON, on: "route-points", in: style)
            }
            if appliedFamilyRev != s.familyRev {
                appliedFamilyRev = s.familyRev
                setShape(s.familyJSON, on: "family", in: style)
            }
            if appliedCursorRev != s.cursorRev {
                appliedCursorRev = s.cursorRev
                setShape(s.cursorJSON, on: "profile-cursor", in: style)
            }
        }

        func applySelectionIfNeeded(style: MLNStyle) {
            guard appliedSelectedKey != pendingSelectedKey else { return }
            appliedSelectedKey = pendingSelectedKey
            let pred = NSPredicate(format: "selKey == %@", pendingSelectedKey ?? "__none__")
            (style.layer(withIdentifier: "run-selected-glow") as? MLNVectorStyleLayer)?.predicate = pred
            (style.layer(withIdentifier: "lift-selected-glow") as? MLNVectorStyleLayer)?.predicate = pred
        }

        func applyRunEmphasisIfNeeded(style: MLNStyle) {
            guard appliedRunEmphasis != pendingRunEmphasis else { return }
            appliedRunEmphasis = pendingRunEmphasis

            let layers: [(id: String, active: Double, dim: Double, focusDim: Double, normal: Double)] = [
                ("run-lines", 1.0, 0.16, 0.3, 1.0),
                ("run-lines-dashed", 1.0, 0.16, 0.3, 1.0),
                ("run-lines-tour", 0.95, 0.12, 0.25, 0.7),
                ("run-areas", 0.2, 0.04, 0.05, 0.13),
                ("run-casing", 0.95, 0.25, 0.3, 0.9),
                ("run-labels", 1.0, 0.18, 0.35, 1.0),
            ]
            for item in layers {
                let value = pendingRunEmphasis.opacityExpression(
                    active: item.active, dim: item.dim, focusDim: item.focusDim, normal: item.normal
                )
                let expr: NSExpression
                if let number = value as? Double {
                    expr = NSExpression(forConstantValue: number)
                } else {
                    expr = NSExpression(mglJSONObject: value)
                }
                if let line = style.layer(withIdentifier: item.id) as? MLNLineStyleLayer {
                    line.lineOpacity = expr
                } else if let fill = style.layer(withIdentifier: item.id) as? MLNFillStyleLayer {
                    fill.fillOpacity = expr
                } else if let sym = style.layer(withIdentifier: item.id) as? MLNSymbolStyleLayer {
                    sym.textOpacity = expr
                }
            }
        }

        func applyPendingCamera(mapView: MLNMapView) {
            guard let cmd = pendingCameraCommand, cmd.id != appliedCameraCommandId else { return }
            // Wacht tot MapView echte afmetingen heeft, anders negeert MapLibre de edgePadding.
            guard mapView.bounds.width > 50, mapView.bounds.height > 50 else { return }

            appliedCameraCommandId = cmd.id
            let topPad = cameraTopInset
            let maxBottomPad = max(40, mapView.bounds.height - topPad - 120)
            let bottomPad = min(max(sheetBottomInset + 16, 40), maxBottomPad)
            let padding = UIEdgeInsets(top: topPad, left: 28, bottom: bottomPad, right: 28)

            switch cmd.kind {
            case let .fitBounds(bbox, animated):
                guard bbox.count == 4 else { return }
                let bounds = MLNCoordinateBounds(
                    sw: CLLocationCoordinate2D(latitude: bbox[1], longitude: bbox[0]),
                    ne: CLLocationCoordinate2D(latitude: bbox[3], longitude: bbox[2])
                )
                mapView.setVisibleCoordinateBounds(bounds, edgePadding: padding, animated: animated, completionHandler: nil)
            case let .flyTo(lon, lat, zoom, animated):
                mapView.setCenter(CLLocationCoordinate2D(latitude: lat, longitude: lon), zoomLevel: zoom, animated: animated)
            }
        }

        private func setShape(_ json: String, on sourceId: String, in style: MLNStyle) {
            guard let source = style.source(withIdentifier: sourceId) as? MLNShapeSource else {
                SkiMapView.logger.error("Kaartbron ontbreekt in stijl: \(sourceId, privacy: .public)")
                return
            }
            guard let data = json.data(using: .utf8) else { return }
            do {
                let shape = try MLNShape(data: data, encoding: String.Encoding.utf8.rawValue)
                source.shape = shape
            } catch {
                SkiMapView.logger.error("Ongeldige GeoJSON voor \(sourceId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let mapView = gesture.view as? MLNMapView else { return }
            let point = gesture.location(in: mapView)
            if isPickingRoutePoint {
                let coord = mapView.convert(point, toCoordinateFrom: mapView)
                onEmptyTap(coord.longitude, coord.latitude)
                return
            }
            let rect = CGRect(x: point.x - 18, y: point.y - 18, width: 36, height: 36)

            // 1. Plekken (hutten, restaurants, voorzieningen, toppen)
            if let poiFeature = mapView.visibleFeatures(in: rect, styleLayerIdentifiers: ["places-dots", "places-dots-detail", "places-labels"]).first,
               let id = poiFeature.attribute(forKey: "id") as? String {
                let area = (poiFeature.attribute(forKey: "area") as? String) ?? ""
                onPick(.poi(area: area, id: id))
                return
            }

            // 2. Pistes
            let runLayers: Set<String> = ["run-lines", "run-lines-dashed", "run-lines-tour", "run-areas", "run-casing", "run-labels"]
            if let runFeature = mapView.visibleFeatures(in: rect, styleLayerIdentifiers: runLayers).first(where: {
                ($0.attribute(forKey: "kind") as? String) == "run"
            }),
               let group = runFeature.attribute(forKey: "group") as? String {
                let area = (runFeature.attribute(forKey: "area") as? String) ?? ""
                onPick(.run(area: area, group: group))
                return
            }

            // 3. Liften
            let liftLayers: Set<String> = ["lift-lines", "lift-casing", "lift-labels", "lift-direction"]
            if let liftFeature = mapView.visibleFeatures(in: rect, styleLayerIdentifiers: liftLayers).first(where: {
                ($0.attribute(forKey: "kind") as? String) == "lift"
            }),
               let id = liftFeature.attribute(forKey: "id") as? String {
                let area = (liftFeature.attribute(forKey: "area") as? String) ?? ""
                onPick(.lift(area: area, id: id))
                return
            }

            // 4. Wereldgebieden / clusters
            let worldLayers: Set<String> = ["world-clusters", "world-cluster-count", "world-points", "world-labels"]
            if let worldFeature = mapView.visibleFeatures(in: rect, styleLayerIdentifiers: worldLayers).first {
                if worldFeature.attribute(forKey: "point_count") != nil || worldFeature.attribute(forKey: "cluster") != nil {
                    let coord = worldFeature.coordinate
                    onPick(.cluster(lon: coord.longitude, lat: coord.latitude))
                    return
                }
                if let id = worldFeature.attribute(forKey: "id") as? String {
                    onPick(.area(id: id))
                    return
                }
            }

            // 5. Lege kaart
            let coord = mapView.convert(point, toCoordinateFrom: mapView)
            onEmptyTap(coord.longitude, coord.latitude)
        }
    }
}

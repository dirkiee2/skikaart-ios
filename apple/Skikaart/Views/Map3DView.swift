import os
import SwiftUI
import UIKit
import WebKit

/// 3D-kaart van het huidige kaartbeeld: reliëf (terrein) met pistes, liften en plekken.
/// MapLibre Native voor iOS tekent nog geen 3D-terrein; daarom draait deze weergave op MapLibre GL JS in een
/// `WKWebView`, met precies dezelfde kaartstijl en gegevens als de gewone kaart. Werkt alleen met internet.
struct Map3DView: View {
    let presentation: Map3DPresentation
    @Environment(\.dismiss) private var dismiss

    @State private var html: String?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var reloadTrigger = 0

    var body: some View {
        NavigationStack {
            ZStack {
                if let html {
                    Map3DWebView(
                        html: html,
                        reloadTrigger: reloadTrigger,
                        onLoaded: {
                            isLoading = false
                            errorMessage = nil
                        },
                        onError: { message in
                            isLoading = false
                            errorMessage = message
                        }
                    )
                    .ignoresSafeArea(edges: .bottom)
                }

                if isLoading && errorMessage == nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("3D-terrein laden…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { SkikaartColor.snow.ignoresSafeArea() }
                    .allowsHitTesting(false)
                }

                if let errorMessage {
                    ContentUnavailableView {
                        Label("Geen 3D-kaart", systemImage: "wifi.slash")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Opnieuw") {
                            self.errorMessage = nil
                            isLoading = true
                            reloadTrigger += 1
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { SkikaartColor.snow.ignoresSafeArea() }
                }
            }
            .navigationTitle(presentation.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .accessibilityLabel("Sluit 3D-kaart")
                }
            }
        }
        .task {
            guard html == nil else { return }
            let images = Map3DPage.imageDataURLs(dark: presentation.isDark)
            let presentation = presentation
            let page = await Task.detached(priority: .userInitiated) {
                Map3DPage.html(for: presentation, images: images)
            }.value
            if let page {
                html = page
            } else {
                isLoading = false
                errorMessage = "De kaartgegevens konden niet worden klaargezet voor 3D."
            }
        }
    }
}

/// Bouwt de HTML-pagina met de samengestelde kaartstijl (inclusief terrein) en de kaartafbeeldingen.
enum Map3DPage {
    static let terrainExaggeration = 1.3

    /// Kaartafbeeldingen (liftpijl en plek-icoontjes) als data-URL's, op schaal 3.
    @MainActor
    static func imageDataURLs(dark: Bool) -> [String: String] {
        var out: [String: String] = [:]
        for kind in PoiMapIcons.kinds {
            if let png = PoiMapIcons.image(for: kind, dark: dark).pngData() {
                out["poi-\(kind)"] = "data:image/png;base64,\(png.base64EncodedString())"
            }
        }
        let arrow = PoiMapIcons.liftArrowImage(dark: dark)
        if let png = arrow.pngData() {
            out["lift-arrow"] = "data:image/png;base64,\(png.base64EncodedString())"
            out["__scale_lift-arrow"] = "\(Int(arrow.scale))"
        }
        return out
    }

    static func composedStyle(_ styleJSON: String, sources: MapSourcesSnapshot) -> String? {
        guard let data = styleJSON.data(using: .utf8),
              var style = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var styleSources = style["sources"] as? [String: Any] else {
            return nil
        }
        let injections: [(String, String)] = [
            ("world-areas", sources.worldAreasJSON),
            ("runs", sources.runsJSON),
            ("skied-runs", sources.skiedRunsJSON),
            ("lifts", sources.liftsJSON),
            ("stations", sources.stationsJSON),
            ("places", sources.placesJSON),
            ("track", sources.trackJSON),
            ("route-lines", sources.routeLinesJSON),
            ("route-points", sources.routePointsJSON),
            ("family", sources.familyJSON),
        ]
        for (id, json) in injections {
            guard var source = styleSources[id] as? [String: Any],
                  let bytes = json.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: bytes) else { continue }
            source["data"] = parsed
            styleSources[id] = source
        }
        style["sources"] = styleSources
        if styleSources["terrain"] != nil {
            style["terrain"] = ["source": "terrain", "exaggeration": terrainExaggeration]
        }
        guard let out = try? JSONSerialization.data(withJSONObject: style),
              let text = String(data: out, encoding: .utf8) else {
            return nil
        }
        return text
    }

    static func html(for presentation: Map3DPresentation, images: [String: String]) -> String? {
        guard let style = composedStyle(presentation.styleJSON, sources: presentation.sources) else { return nil }
        let camera: [String: Double] = [
            "lon": presentation.lon,
            "lat": presentation.lat,
            "zoom": presentation.zoom,
            "bearing": presentation.bearing,
        ]
        guard let cameraData = try? JSONSerialization.data(withJSONObject: camera),
              let cameraJSON = String(data: cameraData, encoding: .utf8),
              let imagesData = try? JSONSerialization.data(withJSONObject: images),
              let imagesJSON = String(data: imagesData, encoding: .utf8) else {
            return nil
        }
        // `</` mag niet letterlijk in een <script>-blok staan.
        let safeStyle = style.replacingOccurrences(of: "</", with: "<\\/")
        let bg = presentation.isDark ? "#0f1722" : "#f2f5f8"
        let darkCss = presentation.isDark
            ? """
              .maplibregl-ctrl-group { background: rgba(20, 28, 40, 0.88); box-shadow: 0 2px 10px rgba(0,0,0,0.45); }
              .maplibregl-ctrl-group button + button { border-top-color: rgba(255,255,255,0.14); }
              .maplibregl-ctrl-group button .maplibregl-ctrl-icon { filter: invert(1) brightness(1.15); }
              .maplibregl-ctrl-attrib { background: rgba(20, 28, 40, 0.82); color: #dbe6f2; }
              .maplibregl-ctrl-attrib a { color: #93c5fd; }
              .maplibregl-ctrl-attrib-button { filter: invert(1); }
              """
            : ""
        return template
            .replacingOccurrences(of: "__BG__", with: bg)
            .replacingOccurrences(of: "__DARK_CSS__", with: darkCss)
            .replacingOccurrences(of: "__CAMERA__", with: cameraJSON)
            .replacingOccurrences(of: "__IMAGES__", with: imagesJSON)
            .replacingOccurrences(of: "__STYLE__", with: safeStyle)
    }

    private static let template = """
    <!doctype html>
    <html lang="nl">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
    <style>
      html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: __BG__; overflow: hidden; }
      .maplibregl-ctrl-bottom-right { margin-bottom: 24px; }
      __DARK_CSS__
    </style>
    </head>
    <body>
    <div id="map"></div>
    <script id="style" type="application/json">__STYLE__</script>
    <script>
    var CAMERA = __CAMERA__;
    var IMAGES = __IMAGES__;
    function post(type, message) {
      try { window.webkit.messageHandlers.skikaart3D.postMessage({ type: type, message: String(message || "") }); } catch (e) {}
    }
    window.addEventListener("error", function (e) { post("log", "fout: " + e.message); });
    function loadCss(href) {
      var l = document.createElement("link"); l.rel = "stylesheet"; l.href = href; document.head.appendChild(l);
    }
    function loadScript(src, ok, fail) {
      var s = document.createElement("script"); s.src = src; s.onload = ok; s.onerror = fail; document.head.appendChild(s);
    }
    function preloadImages() {
      var names = Object.keys(IMAGES).filter(function (k) { return k.indexOf("__") !== 0; });
      return Promise.all(names.map(function (name) {
        return new Promise(function (resolve) {
          var img = new Image();
          img.onload = function () { resolve([name, img]); };
          img.onerror = function () { resolve(null); };
          img.src = IMAGES[name];
        });
      })).then(function (list) {
        var out = {};
        list.forEach(function (item) { if (item) out[item[0]] = item[1]; });
        return out;
      });
    }
    function start() {
      if (!window.maplibregl) { post("error", "Kon de 3D-kaart niet laden. 3D werkt alleen met internet."); return; }
      preloadImages().then(function (loaded) {
        var style = JSON.parse(document.getElementById("style").textContent);
        var map = new maplibregl.Map({
          container: "map",
          style: style,
          center: [CAMERA.lon, CAMERA.lat],
          zoom: CAMERA.zoom,
          bearing: CAMERA.bearing,
          pitch: 62,
          maxPitch: 78,
          attributionControl: { compact: true },
          fadeDuration: 0
        });
        function addImage(name) {
          if (!loaded[name] || map.hasImage(name)) return;
          var ratio = name === "lift-arrow" ? Number(IMAGES["__scale_lift-arrow"] || 3) : 3;
          map.addImage(name, loaded[name], { pixelRatio: ratio });
        }
        map.on("styleimagemissing", function (e) { addImage(e.id); });
        map.on("style.load", function () { Object.keys(loaded).forEach(addImage); });
        map.addControl(new maplibregl.NavigationControl({ visualizePitch: true }), "bottom-right");
        var reported = false;
        map.on("load", function () {
          reported = true;
          post("loaded", "");
          var attrib = document.querySelector(".maplibregl-ctrl-attrib");
          if (attrib) attrib.classList.remove("maplibregl-compact-show");
        });
        map.on("error", function (e) { post("log", (e && e.error && e.error.message) || "kaartfout"); });
        setTimeout(function () { if (!reported) { reported = true; post("loaded", ""); } }, 15000);
      });
    }
    var CDN = [
      "https://unpkg.com/maplibre-gl@5/dist/maplibre-gl",
      "https://cdn.jsdelivr.net/npm/maplibre-gl@5/dist/maplibre-gl"
    ];
    function tryCdn(i) {
      if (i >= CDN.length) { post("error", "Kon de 3D-kaart niet laden. 3D werkt alleen met internet."); return; }
      loadCss(CDN[i] + ".css");
      loadScript(CDN[i] + ".js", start, function () { tryCdn(i + 1); });
    }
    tryCdn(0);
    </script>
    </body>
    </html>
    """
}

private struct Map3DWebView: UIViewRepresentable {
    let html: String
    let reloadTrigger: Int
    let onLoaded: () -> Void
    let onError: (String) -> Void

    private static let logger = Logger(subsystem: "nl.skikaart.app", category: "Map3D")

    func makeCoordinator() -> Coordinator {
        Coordinator(html: html, onLoaded: onLoaded, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.userContentController.add(context.coordinator, name: "skikaart3D")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.isInspectable = true
        context.coordinator.lastReloadTrigger = reloadTrigger
        webView.loadHTMLString(html, baseURL: AppConstants.webBase)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoaded = onLoaded
        context.coordinator.onError = onError
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            context.coordinator.didAutoRetry = false
            webView.loadHTMLString(html, baseURL: AppConstants.webBase)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "skikaart3D")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let html: String
        var onLoaded: () -> Void
        var onError: (String) -> Void
        var lastReloadTrigger = 0
        var didAutoRetry = false

        init(html: String, onLoaded: @escaping () -> Void, onError: @escaping (String) -> Void) {
            self.html = html
            self.onLoaded = onLoaded
            self.onError = onError
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            let text = (body["message"] as? String) ?? ""
            switch type {
            case "loaded":
                onLoaded()
            case "error":
                onError(text)
            default:
                Map3DWebView.logger.notice("[3D-kaart] \(text, privacy: .public)")
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if !didAutoRetry {
                didAutoRetry = true
                webView.loadHTMLString(html, baseURL: AppConstants.webBase)
                return
            }
            onError("De 3D-weergave is gestopt, waarschijnlijk door te weinig geheugen. Sluit andere apps en probeer het opnieuw.")
        }
    }
}

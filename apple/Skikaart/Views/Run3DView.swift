import os
import SwiftUI
import WebKit

public struct Run3DPresentation: Identifiable, Sendable, Equatable {
    public var id: String { "\(areaId)|\(group)|\(fly)" }
    public let areaId: String
    public let group: String
    public let title: String
    public let fly: Bool

    /// Zelfde tekenset als JavaScript `encodeURIComponent` (ECMA-262) zodat `|`, `:`, `&`, `=`, `/` exact gelijk gecodeerd worden.
    private static let uriComponentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    public var embedURL: URL {
        let raw = "\(areaId)|\(group)"
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: Self.uriComponentAllowed) ?? raw
        let suffix = fly ? "&vlieg=1" : ""
        return URL(string: "\(AppConstants.webBase.absoluteString)#embed3d=\(encoded)\(suffix)") ?? AppConstants.webBase
    }
}

/// 3D-terrein en vlucht over de piste in een `.fullScreenCover` met systeem-`NavigationStack` en `WKWebView`.
struct Run3DView: View {
    let presentation: Run3DPresentation
    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var crashed = false
    @State private var reloadTrigger = 0

    /// UI-tests kunnen met `-skikaart3DTestPage YES` een lege pagina laden: de CI-simulator heeft geen grafische
    /// chip en raakte overbelast door het echte WebGL-terrein, waardoor de volgende app-start vastliep.
    private static func pageURL(for presentation: Run3DPresentation) -> URL {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: AppConstants.lightweight3DArgumentKey) {
            return URL(string: "about:blank")!
        }
        #endif
        return presentation.embedURL
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Run3DWebView(
                    url: Self.pageURL(for: presentation),
                    reloadTrigger: reloadTrigger,
                    onLoadFinished: {
                        isLoading = false
                        errorMessage = nil
                    },
                    onError: { message in
                        isLoading = false
                        errorMessage = message
                    },
                    onCrash: {
                        isLoading = false
                        crashed = true
                    }
                )
                .ignoresSafeArea(edges: .bottom)

                if isLoading && errorMessage == nil && !crashed {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("3D-terrein laden…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { SkikaartColor.snow }
                    .allowsHitTesting(false)
                }

                if errorMessage != nil || crashed {
                    ContentUnavailableView {
                        Label(
                            crashed ? "3D-weergave gestopt" : "Geen verbinding voor 3D",
                            systemImage: crashed ? "exclamationmark.triangle" : "wifi.slash"
                        )
                    } description: {
                        Text(
                            crashed
                                ? "De 3D-weergave is gestopt, waarschijnlijk door te weinig geheugen. Sluit andere apps en probeer het opnieuw."
                                : (errorMessage ?? "3D werkt alleen met internet. Probeer het opnieuw met bereik.")
                        )
                    } actions: {
                        Button("Opnieuw") {
                            errorMessage = nil
                            crashed = false
                            isLoading = true
                            reloadTrigger += 1
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { SkikaartColor.snow }
                }
            }
            .navigationTitle("\(presentation.fly ? "Vlucht" : "3D") · \(presentation.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .accessibilityLabel("Sluit 3D-weergave")
                    .accessibilityIdentifier("run3d.closeButton")
                }
            }
        }
    }
}

private struct Run3DWebView: UIViewRepresentable {
    let url: URL
    let reloadTrigger: Int
    let onLoadFinished: () -> Void
    let onError: (String) -> Void
    let onCrash: () -> Void

    private static let logger = Logger(subsystem: "nl.skikaart.app", category: "Run3D")

    private static let forwardErrorsScript = """
    (function () {
      var send = function (m) {
        try { window.webkit.messageHandlers.skikaartLog.postMessage(String(m).slice(0, 500)); } catch (e) {}
      };
      window.addEventListener("error", function (e) { send("fout: " + e.message); });
      window.addEventListener("unhandledrejection", function (e) { send("promise: " + (e.reason && e.reason.message || e.reason)); });
      var ce = console.error;
      console.error = function () { send("console: " + Array.prototype.join.call(arguments, " ")); ce.apply(console, arguments); };
      var cw = console.warn;
      console.warn = function () { send("warn: " + Array.prototype.join.call(arguments, " ")); cw.apply(console, arguments); };
      send("geladen: " + location.href + " webgl=" + !!document.createElement("canvas").getContext("webgl2"));
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(targetURL: url, onLoadFinished: onLoadFinished, onError: onError, onCrash: onCrash)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let script = WKUserScript(source: Self.forwardErrorsScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        config.userContentController.add(context.coordinator, name: "skikaartLog")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        #if DEBUG
        webView.isInspectable = true
        #endif
        context.coordinator.lastReloadTrigger = reloadTrigger
        Self.logger.notice("[3D] open: \(url.absoluteString, privacy: .private)")
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.targetURL = url
        context.coordinator.onLoadFinished = onLoadFinished
        context.coordinator.onError = onError
        context.coordinator.onCrash = onCrash
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            context.coordinator.didAutoRetry = false
            Self.logger.notice("[3D] reload: \(url.absoluteString, privacy: .private)")
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        // Stop het laden en tekenen meteen: anders werkt de WebGL-pagina door tot de webweergave is opgeruimd.
        // Eerst de delegate los, zodat een beëindigd webproces niet automatisch opnieuw laadt.
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "skikaartLog")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var targetURL: URL
        var onLoadFinished: () -> Void
        var onError: (String) -> Void
        var onCrash: () -> Void
        var lastReloadTrigger = 0
        var didAutoRetry = false

        init(targetURL: URL, onLoadFinished: @escaping () -> Void, onError: @escaping (String) -> Void, onCrash: @escaping () -> Void) {
            self.targetURL = targetURL
            self.onLoadFinished = onLoadFinished
            self.onError = onError
            self.onCrash = onCrash
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            Run3DWebView.logger.notice("[3D] \(String(describing: message.body), privacy: .private)")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Run3DWebView.logger.notice("[3D] didFinish: \(webView.url?.absoluteString ?? "nil", privacy: .private)")
            onLoadFinished()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            Run3DWebView.logger.notice("[3D] process terminated (didAutoRetry=\(self.didAutoRetry))")
            if !didAutoRetry {
                didAutoRetry = true
                // Laad altijd de oorspronkelijke #embed3d-URL opnieuw; webView.reload() zou een door de web-app
                // overschreven hash (#gebied=...) herladen zonder embed3d-modus.
                Run3DWebView.logger.notice("[3D] auto-retry: \(self.targetURL.absoluteString, privacy: .private)")
                webView.load(URLRequest(url: targetURL))
                return
            }
            onCrash()
        }

        private func handleError(_ error: Error) {
            let nsErr = error as NSError
            // -999: eerdere laadactie afgebroken (bijv. hash-wijziging); geen echte fout.
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                return
            }
            onError("3D werkt alleen met internet. (\(nsErr.localizedDescription))")
        }
    }
}

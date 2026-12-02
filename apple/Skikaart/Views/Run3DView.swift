import os
import SwiftUI
import WebKit

public struct Run3DPresentation: Identifiable, Sendable, Equatable {
    public var id: String { "\(areaId)|\(group)|\(fly)" }
    public let areaId: String
    public let group: String
    public let title: String
    public let fly: Bool
}

/// 3D-terrein en vlucht over de piste in een `.fullScreenCover` met systeem-`NavigationStack` en `WKWebView`.
struct Run3DView: View {
    let presentation: Run3DPresentation
    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var crashed = false
    @State private var reloadTrigger = 0

    private var targetURL: URL {
        let encoded = "\(presentation.areaId)|\(presentation.group)"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "\(presentation.areaId)|\(presentation.group)"
        let suffix = presentation.fly ? "&vlieg=1" : ""
        return URL(string: "\(AppConstants.webBase.absoluteString)#embed3d=\(encoded)\(suffix)") ?? AppConstants.webBase
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Run3DWebView(
                    url: targetURL,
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
                        .buttonStyle(.borderedProminent)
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
      send("geladen: " + location.href + " webgl=" + !!document.createElement("canvas").getContext("webgl2"));
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadFinished: onLoadFinished, onError: onError, onCrash: onCrash)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let script = WKUserScript(source: Self.forwardErrorsScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        config.userContentController.add(context.coordinator, name: "skikaartLog")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        context.coordinator.lastReloadTrigger = reloadTrigger
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoadFinished = onLoadFinished
        context.coordinator.onError = onError
        context.coordinator.onCrash = onCrash
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            context.coordinator.didAutoRetry = false
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "skikaartLog")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onLoadFinished: () -> Void
        var onError: (String) -> Void
        var onCrash: () -> Void
        var lastReloadTrigger = 0
        var didAutoRetry = false

        init(onLoadFinished: @escaping () -> Void, onError: @escaping (String) -> Void, onCrash: @escaping () -> Void) {
            self.onLoadFinished = onLoadFinished
            self.onError = onError
            self.onCrash = onCrash
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            Run3DWebView.logger.info("[3D] \(String(describing: message.body), privacy: .public)")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadFinished()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if !didAutoRetry {
                didAutoRetry = true
                webView.reload()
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

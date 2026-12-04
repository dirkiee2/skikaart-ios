import SwiftUI

/// Identificeerbare wrapper voor een extern geopend `.slopes`- of `.gpx`-bestand via "Open in Skikaart".
struct IncomingTrackFile: Equatable, Identifiable {
    let id = UUID()
    let url: URL
}

@main
struct SkikaartApp: App {
    @State private var launchTarget: String? = UserDefaults.standard.string(forKey: AppConstants.startArgumentKey)
    @State private var incomingTrackFile: IncomingTrackFile?

    var body: some Scene {
        WindowGroup {
            RootTabView(launchTarget: launchTarget, incomingTrackFile: incomingTrackFile)
                .onOpenURL { url in
                    if url.isFileURL || ["slopes", "gpx", "zip"].contains(url.pathExtension.lowercased()) {
                        incomingTrackFile = IncomingTrackFile(url: url)
                    } else {
                        launchTarget = url.absoluteString
                    }
                }
        }
    }
}

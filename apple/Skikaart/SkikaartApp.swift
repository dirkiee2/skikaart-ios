import SwiftUI
import UserNotifications

/// Identificeerbare wrapper voor een extern geopend spoorbestand via "Open in Skikaart".
struct IncomingTrackFile: Equatable, Identifiable {
    let id = UUID()
    let url: URL
}

@main
struct SkikaartApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = FamilyNotificationPresenter.shared
    }

    @State private var launchTarget: String? = UserDefaults.standard.string(forKey: AppConstants.startArgumentKey)
    @State private var incomingTrackFile: IncomingTrackFile?

    var body: some Scene {
        WindowGroup {
            RootTabView(launchTarget: launchTarget, incomingTrackFile: incomingTrackFile)
                .environment(\.locale, .dutch)
                .onOpenURL { url in
                    if url.isFileURL || ["slopes", "gpx", "zip", "fit"].contains(url.pathExtension.lowercased()) {
                        incomingTrackFile = IncomingTrackFile(url: url)
                    } else {
                        launchTarget = url.absoluteString
                    }
                }
        }
    }
}

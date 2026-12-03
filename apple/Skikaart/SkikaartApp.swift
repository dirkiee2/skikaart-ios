import SwiftUI

@main
struct SkikaartApp: App {
    @State private var launchTarget: String? = UserDefaults.standard.string(forKey: AppConstants.startArgumentKey)

    var body: some Scene {
        WindowGroup {
            RootTabView(launchTarget: launchTarget)
                .onOpenURL { url in
                    launchTarget = url.absoluteString
                }
        }
    }
}

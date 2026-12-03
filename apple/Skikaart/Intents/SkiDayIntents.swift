import AppIntents
import Foundation

/// Brug tussen Siri / Opdrachten (`AppIntent`) en het actieve `AppModel`.
@MainActor
public final class SkiDayIntentRouter {
    public enum Action: Sendable, Equatable {
        case startSkiDay
        case stopSkiDay
    }

    public static let shared = SkiDayIntentRouter()

    public private(set) var pendingAction: Action?
    public var handler: (@MainActor (Action) async -> Void)?

    private init() {}

    public func dispatch(_ action: Action) async {
        if let handler {
            pendingAction = nil
            await handler(action)
        } else {
            pendingAction = action
        }
    }

    public func consumePending() -> Action? {
        defer { pendingAction = nil }
        return pendingAction
    }
}

/// Siri & Opdrachten-actie: "Start mijn skidag in Skikaart".
public struct StartSkiDayIntent: AppIntent {
    public static let title: LocalizedStringResource = "Start mijn skidag"
    public static let description = IntentDescription("Start de GPS-opname van je skidag in Skikaart.")
    public static let openAppWhenRun: Bool = true

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        await SkiDayIntentRouter.shared.dispatch(.startSkiDay)
        return .result(dialog: "Skidag gestart in Skikaart.")
    }
}

/// Siri & Opdrachten-actie: "Stop mijn skidag in Skikaart".
public struct StopSkiDayIntent: AppIntent {
    public static let title: LocalizedStringResource = "Stop mijn skidag"
    public static let description = IntentDescription("Stopt de opname van je skidag in Skikaart.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        await SkiDayIntentRouter.shared.dispatch(.stopSkiDay)
        return .result(dialog: "Skidag gestopt.")
    }
}

/// Maakt de Siri-commando's automatisch beschikbaar in de Opdrachten-app en Spotlight.
public struct SkikaartShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSkiDayIntent(),
            phrases: [
                "Start mijn skidag in \(.applicationName)",
                "Begin mijn skidag in \(.applicationName)",
                "Start skidag met \(.applicationName)",
            ],
            shortTitle: "Start skidag",
            systemImageName: "figure.skiing.downhill"
        )
        AppShortcut(
            intent: StopSkiDayIntent(),
            phrases: [
                "Stop mijn skidag in \(.applicationName)",
                "Stop skidag in \(.applicationName)",
            ],
            shortTitle: "Stop skidag",
            systemImageName: "stop.circle"
        )
    }
}

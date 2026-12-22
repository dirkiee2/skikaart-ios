import AppIntents

/// De knoppen op het toegangsscherm en in het Dynamic Island voert iOS uit in het proces van de app.
/// De app koppelt hier zijn opname. In de widget-extensie blijft de koppeling leeg.
@MainActor
public enum SkiDayPauseRelay {
    /// Pauzeert (`true`) of hervat (`false`). Geeft `false` terug als er geen opname loopt.
    public static var handler: ((Bool) -> Bool)?

    static func request(paused: Bool) throws {
        guard handler?(paused) == true else { throw SkiDayPauseError.noRecording }
    }
}

enum SkiDayPauseError: Error, CustomLocalizedStringResourceConvertible {
    case noRecording
    var localizedStringResource: LocalizedStringResource { "Er loopt geen skidag. Open Skikaart om te hervatten." }
}

public struct PauseSkiDayIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Pauzeer mijn skidag"
    public static let description = IntentDescription("Zet de opname van je skidag op pauze.")

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try SkiDayPauseRelay.request(paused: true)
        return .result()
    }
}

public struct ResumeSkiDayIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Hervat mijn skidag"
    public static let description = IntentDescription("Gaat verder met de opname van je skidag.")

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        try SkiDayPauseRelay.request(paused: false)
        return .result()
    }
}

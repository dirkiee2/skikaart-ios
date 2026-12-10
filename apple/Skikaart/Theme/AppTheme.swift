import SwiftUI

public enum AppConstants {
    public static let webBase = URL(string: "https://ski-app.skikaart.workers.dev/")!
    public static let startArgumentKey = "skikaartStart"
    /// Alleen voor UI-tests (Debug): laad een lege pagina in de 3D-weergave in plaats van het WebGL-terrein.
    public static let lightweight3DArgumentKey = "skikaart3DTestPage"
    public static let privacyURL = webBase.appendingPathComponent("privacy")
    public static let supportURL = webBase.appendingPathComponent("support")
    public static let supportEmail = "dirkvanduijvenbode48@gmail.com"
}

enum SkikaartColor {
    static let ink = Color("Ink")
    static let ink2 = Color("Ink2")
    static let ink3 = Color("Ink3")
    static let sheet = Color("Sheet")
    static let paper = Color("Paper")
    static let surface = Color("Surface")
    static let snow = Color("Snow")
    static let line = Color("Line")
    static let track = Color("Track")
    static let ok = Color("Ok")
    static let okBg = Color("OkBg")
    static let warn = Color("Warn")
    static let warnBg = Color("WarnBg")
    static let danger = Color("Danger")
    static let dangerBg = Color("DangerBg")
}

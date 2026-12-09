import Foundation

/// Teksten voor de twee glazen pillen linksboven op de kaart. Altijd nl_NL.
public enum MapPillText {
    public static func areaSubtitle(runCount: Int) -> String {
        runCount == 1 ? "1 piste" : "\(runCount) pistes"
    }

    /// Afgerond op hele graden (half weg van nul), met echte minteken U+2212; nooit "-0".
    public static func temperature(_ celsius: Double) -> String {
        let rounded = Int(celsius.rounded())
        if rounded < 0 { return "\u{2212}\(-rounded)°" }
        return "\(rounded)°"
    }

    public static func weatherSubtitle(summitElevation: Int?) -> String? {
        guard let summitElevation else { return nil }
        return "top \(PisteFormat.altitude(Double(summitElevation)))"
    }
}

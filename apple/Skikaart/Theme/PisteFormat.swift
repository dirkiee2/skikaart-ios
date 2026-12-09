import Foundation

/// Teksten voor pistekaartjes. Altijd nl_NL, los van de taal van het toestel.
public enum PisteFormat {
    private static func number(_ value: Double, decimals: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: value)) ?? String(Int(value.rounded()))
    }

    /// Naam, anders "Piste {ref}", anders het soortlabel.
    public static func title(name: String, ref: String, kindLabel: String) -> String {
        if !name.isEmpty { return name }
        if !ref.isEmpty { return "Piste \(ref)" }
        return kindLabel
    }

    /// Onder 1000 m hele meters ("612 m"), anders kilometers met 1 decimaal ("2,1 km").
    public static func length(_ meters: Double) -> String {
        if meters.rounded() < 1000 { return "\(number(meters, decimals: 0)) m" }
        return "\(number(meters / 1000, decimals: 1)) km"
    }

    /// Hele meters met duizendtalpunt ("2.620 m").
    public static func altitude(_ meters: Double) -> String {
        "\(number(meters, decimals: 0)) m"
    }

    public static func cardSubtitle(lengthM: Double, startAltitude: Double?) -> String {
        guard let startAltitude else { return length(lengthM) }
        return "\(length(lengthM)) · start \(altitude(startAltitude))"
    }

    public static func startLine(difficulty: String, startAltitude: Double?) -> String {
        guard let startAltitude else { return difficulty }
        return "\(difficulty) · start op \(altitude(startAltitude))"
    }

    public static func cardAccessibility(name: String, difficulty: String, lengthM: Double, startAltitude: Double?) -> String {
        var parts = [name, difficulty, length(lengthM)]
        if let startAltitude { parts.append("start op \(altitude(startAltitude))") }
        return parts.joined(separator: ", ")
    }
}

extension RunSummary {
    public var displayTitle: String {
        PisteFormat.title(name: props.name, ref: props.ref, kindLabel: kindLabel)
    }
}

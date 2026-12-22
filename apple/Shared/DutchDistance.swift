import Foundation

/// Afstanden in Nederlandse notatie, los van de taal van het toestel. Gedeeld door app, widget en Watch.
public enum DutchDistance {
    public static func number(_ value: Double, decimals: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: value)) ?? String(Int(value.rounded()))
    }

    /// Onder 1000 m hele meters ("612 m"), anders kilometers met 1 decimaal ("2,1 km").
    public static func text(_ meters: Double) -> String {
        if meters.rounded() < 1000 { return "\(number(meters, decimals: 0)) m" }
        return "\(kilometers(meters)) km"
    }

    /// Alleen het getal in kilometers met 1 decimaal ("2,1").
    public static func kilometers(_ meters: Double) -> String {
        number(meters / 1000, decimals: 1)
    }
}

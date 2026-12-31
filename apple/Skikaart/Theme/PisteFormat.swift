import Foundation

/// Teksten voor pistekaartjes. Altijd nl_NL, los van de taal van het toestel.
public enum PisteFormat {
    /// Naam, anders "Piste {ref}", anders het soortlabel.
    public static func title(name: String, ref: String, kindLabel: String) -> String {
        if !name.isEmpty { return name }
        if !ref.isEmpty { return "Piste \(ref)" }
        return kindLabel
    }

    /// Korte naam van een herkende piste. In de kaartgegevens staat het nummer soms bij de naam,
    /// en zonder nummer is `ref` gelijk aan de naam. Leeg betekent een naamloze piste.
    public static func matched(name: String, ref: String) -> String? {
        guard !ref.isEmpty else { return nil }
        let isNumber = ref.first?.isNumber == true && !ref.contains(" ")
        return ref == name && !isNumber ? name : "Piste \(ref)"
    }

    /// Onder 1000 m hele meters ("612 m"), anders kilometers met 1 decimaal ("2,1 km").
    public static func length(_ meters: Double) -> String {
        DutchDistance.text(meters)
    }

    /// Hele meters met duizendtalpunt ("2.620 m").
    public static func altitude(_ meters: Double) -> String {
        "\(DutchDistance.number(meters, decimals: 0)) m"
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

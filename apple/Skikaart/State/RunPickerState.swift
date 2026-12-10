import Foundation

/// Toestand van de pistekiezer: de aangetikte piste in het midden, de pistes ten westen links en ten oosten
/// rechts, elk oplopend op afstand. Zo zijn de kaartjes ernaast de dichtstbijzijnde pistes en gaat vegen
/// dezelfde kant op als de kaart.
public struct RunPickerState: Equatable, Sendable {
    public private(set) var keys: [String]
    public private(set) var selectedKey: String
    public let filterNotice: String?

    /// - Parameters:
    ///   - filtered: pistes binnen het actieve filter, in de volgorde van de Pistes-tab (beslist bij gelijke afstand).
    ///   - positions: (lengte, breedte) per piste; pistes zonder positie komen achteraan.
    ///   - filterNotice: alleen getoond als de aangetikte piste buiten het filter valt.
    public static func make(tapped: String, filtered: [String], positions: [String: [Double]], filterNotice: String?) -> RunPickerState {
        let notice = filtered.contains(tapped) ? nil : filterNotice
        let others = filtered.filter { $0 != tapped }
        guard let origin = positions[tapped], origin.count >= 2 else {
            return RunPickerState(keys: [tapped] + others, selectedKey: tapped, filterNotice: notice)
        }
        // Platte benadering: binnen één skigebied ruim nauwkeurig genoeg om op afstand te sorteren.
        let lonScale = cos(origin[1] * .pi / 180)
        var west: [(key: String, distance: Double, order: Int)] = []
        var east: [(key: String, distance: Double, order: Int)] = []
        var unplaced: [String] = []
        for (order, key) in others.enumerated() {
            guard let point = positions[key], point.count >= 2 else {
                unplaced.append(key)
                continue
            }
            let dx = (point[0] - origin[0]) * lonScale
            let dy = point[1] - origin[1]
            let entry = (key: key, distance: dx * dx + dy * dy, order: order)
            if dx < 0 { west.append(entry) } else { east.append(entry) }
        }
        let nearestFirst = { (lhs: (key: String, distance: Double, order: Int), rhs: (key: String, distance: Double, order: Int)) in
            lhs.distance != rhs.distance ? lhs.distance < rhs.distance : lhs.order < rhs.order
        }
        let keys = west.sorted(by: nearestFirst).reversed().map(\.key)
            + [tapped]
            + east.sorted(by: nearestFirst).map(\.key)
            + unplaced
        return RunPickerState(keys: keys, selectedKey: tapped, filterNotice: notice)
    }

    /// Kiest een andere piste; `false` (en niets verandert) als de sleutel ontbreekt.
    @discardableResult
    public mutating func select(_ key: String) -> Bool {
        guard keys.contains(key) else { return false }
        selectedKey = key
        return true
    }

    public var selectedIndex: Int { keys.firstIndex(of: selectedKey) ?? 0 }

    /// Vorige en volgende sleutel, voor zover aanwezig.
    public func neighbors(of key: String) -> [String] {
        guard let i = keys.firstIndex(of: key) else { return [] }
        var result: [String] = []
        if i > keys.startIndex { result.append(keys[i - 1]) }
        if i + 1 < keys.endIndex { result.append(keys[i + 1]) }
        return result
    }

    /// Korte melding over het actieve filter, bv. "Filter: alleen rood · nog te doen".
    public static func filterNotice(colorLabel: String?, skied: SkiedRunFilter) -> String? {
        var parts: [String] = []
        if let colorLabel { parts.append("alleen \(colorLabel.lowercased())") }
        switch skied {
        case .all: break
        case .skied: parts.append("alleen geskied")
        case .todo: parts.append("nog te doen")
        }
        guard !parts.isEmpty else { return nil }
        return "Filter: " + parts.joined(separator: " · ")
    }
}

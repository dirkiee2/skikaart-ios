import Foundation

/// Toestand van de pistekiezer: de kaartjes in volgorde van de Pistes-tab,
/// aangevuld met de aangetikte piste als die buiten het actieve filter valt.
public struct RunPickerState: Equatable, Sendable {
    public private(set) var keys: [String]
    public private(set) var selectedKey: String
    public let filterNotice: String?

    public static func make(tapped: String, filtered: [String], all: [String], filterNotice: String?) -> RunPickerState {
        if filtered.contains(tapped) {
            return RunPickerState(keys: filtered, selectedKey: tapped, filterNotice: nil)
        }
        guard let tappedPos = all.firstIndex(of: tapped) else {
            return RunPickerState(keys: [tapped], selectedKey: tapped, filterNotice: filterNotice)
        }
        // Invoegen vóór de eerste gefilterde piste die in `all` na `tapped` komt.
        let position: [String: Int] = Dictionary(
            all.enumerated().map { pair in (pair.element, pair.offset) }, uniquingKeysWith: { first, _ in first })
        let insertAt = filtered.firstIndex { (position[$0] ?? -1) > tappedPos } ?? filtered.count
        var keys = filtered
        keys.insert(tapped, at: insertAt)
        return RunPickerState(keys: keys, selectedKey: tapped, filterNotice: filterNotice)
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

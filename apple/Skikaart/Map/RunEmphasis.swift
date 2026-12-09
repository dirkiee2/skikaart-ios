import Foundation

/// Welke pistes op de kaart nadruk krijgen: een gekozen piste (focus) of een kleurfilter.
/// De focus gaat vóór het kleurfilter.
public struct RunEmphasis: Equatable, Sendable {
    public var colorHex: String?
    public var focusSelKey: String?

    public init(colorHex: String? = nil, focusSelKey: String? = nil) {
        self.colorHex = colorHex
        self.focusSelKey = focusSelKey
    }

    /// JSON-object voor `NSExpression(mglJSONObject:)`, of een `Double` als er niets te benadrukken valt.
    public func opacityExpression(active: Double, dim: Double, focusDim: Double, normal: Double) -> Any {
        if let key = focusSelKey {
            let eq: [Any] = ["==", ["get", "selKey"], key]
            let expr: [Any] = ["case", eq, active, focusDim]
            return expr
        }
        if let hex = colorHex {
            let eq: [Any] = ["==", ["get", "color"], hex]
            let expr: [Any] = ["case", eq, active, dim]
            return expr
        }
        return normal
    }
}

import CoreGraphics
import Observation

/// Schermpositie van de start van de gekozen piste. De kaart schrijft hierin tijdens pannen en zoomen,
/// zodat alleen het label opnieuw wordt getekend.
@MainActor @Observable
public final class RunPickerAnchor {
    public var startPoint: CGPoint?

    public init() {}
}

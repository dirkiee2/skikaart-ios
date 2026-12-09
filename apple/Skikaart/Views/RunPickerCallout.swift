import SwiftUI

public enum RunCalloutPlacement {
    public static let gap: CGFloat = 48
    public static let edge: CGFloat = 12
    public static let avoidMargin: CGFloat = 10

    /// Linkerbovenhoek van het label: boven de start, binnen het scherm en niet over de kaartknoppen.
    public static func origin(start: CGPoint, size: CGSize, screen: CGSize, avoid: CGRect) -> CGPoint {
        var x = start.x - size.width / 2
        var y = start.y - gap - size.height
        x = min(max(x, edge), max(edge, screen.width - edge - size.width))
        y = max(y, edge)
        let overlapsVertically = y < avoid.maxY + avoidMargin && y + size.height > avoid.minY - avoidMargin
        if overlapsVertically, x + size.width > avoid.minX - avoidMargin {
            x = max(edge, avoid.minX - avoidMargin - size.width)
        }
        return CGPoint(x: x, y: y)
    }

    /// Bovenpunt van het lijntje: onder het label, horizontaal binnen de capsulebocht.
    public static func leaderTop(start: CGPoint, origin: CGPoint, size: CGSize) -> CGPoint {
        let lo = origin.x + 18
        let hi = origin.x + size.width - 18
        return CGPoint(x: min(max(start.x, lo), max(lo, hi)), y: origin.y + size.height)
    }
}

/// Label met lijntje naar de start van de gekozen piste. Vult het hele scherm (net als de kaart).
struct RunPickerCallout: View {
    let run: RunSummary
    let startAltitude: Double?
    let anchor: RunPickerAnchor
    let avoid: CGRect

    @State private var screen = CGSize(width: 390, height: 844)
    @State private var labelSize = CGSize(width: 190, height: 46)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let start = anchor.startPoint {
                let origin = RunCalloutPlacement.origin(start: start, size: labelSize, screen: screen, avoid: avoid)
                let top = RunCalloutPlacement.leaderTop(start: start, origin: origin, size: labelSize)
                Path { path in
                    path.move(to: top)
                    path.addLine(to: start)
                }
                .stroke(.primary.opacity(0.6), lineWidth: 1.5)

                label
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { labelSize = $0 }
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var label: some View {
        HStack(spacing: 8) {
            PisteBadge(
                label: run.props.ref.isEmpty ? run.props.label : run.props.ref,
                colorHex: run.colorHex,
                shape: run.shape,
                accessibilityText: run.difficultyLabel
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(run.displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(PisteFormat.startLine(difficulty: run.difficultyLabel, startAltitude: startAltitude))
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .fixedSize()
        .glassEffect(.regular, in: .capsule)
    }
}

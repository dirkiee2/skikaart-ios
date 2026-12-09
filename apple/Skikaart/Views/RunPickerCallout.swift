import SwiftUI

public enum RunCalloutPlacement {
    public static let gap: CGFloat = 48
    public static let edge: CGFloat = 12
    public static let avoidMargin: CGFloat = 10

    /// Grootste labelbreedte: links van de kaartknoppen, of het scherm minus beide randen.
    public static func maxWidth(screen: CGSize, avoid: CGRect) -> CGFloat {
        if avoid.isEmpty { return screen.width - 2 * edge }
        return avoid.minX - avoidMargin - edge
    }

    /// Linkerbovenhoek van het label: boven de start, binnen het scherm en niet over de kaartknoppen.
    /// `topLimit` is de kleinste toegestane y (veilige bovenrand plus rand).
    public static func origin(start: CGPoint, size: CGSize, screen: CGSize, avoid: CGRect, topLimit: CGFloat) -> CGPoint {
        var x = start.x - size.width / 2
        var y = start.y - gap - size.height
        x = min(max(x, edge), max(edge, screen.width - edge - size.width))
        y = max(y, topLimit)
        let overlapsVertically = y < avoid.maxY + avoidMargin && y + size.height > avoid.minY - avoidMargin
        if !avoid.isEmpty, overlapsVertically, x + size.width > avoid.minX - avoidMargin {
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

    @State private var labelSize = CGSize(width: 190, height: 46)

    var body: some View {
        GeometryReader { proxy in
            let screen = proxy.size
            ZStack(alignment: .topLeading) {
                Color.clear
                let visibleStart = anchor.startPoint.flatMap {
                    CGRect(origin: .zero, size: screen).contains($0) ? $0 : nil
                }
                let topLimit = proxy.safeAreaInsets.top + RunCalloutPlacement.edge
                let origin = visibleStart.map {
                    RunCalloutPlacement.origin(
                        start: $0, size: labelSize, screen: screen, avoid: avoid, topLimit: topLimit
                    )
                } ?? .zero
                if let start = visibleStart {
                    let top = RunCalloutPlacement.leaderTop(start: start, origin: origin, size: labelSize)
                    Path { path in
                        path.move(to: top)
                        path.addLine(to: start)
                    }
                    .stroke(.primary.opacity(0.6), lineWidth: 1.5)
                }

                // De container blijft staan; alleen het glas komt en gaat (zo werkt .materialize).
                // Een vaste breedte geeft de inhoud een echte limiet: het label krimpt om de inhoud
                // heen en de titel kapt af op die breedte.
                GlassEffectContainer {
                    if visibleStart != nil {
                        label
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { labelSize = $0 }
                    }
                }
                .frame(width: RunCalloutPlacement.maxWidth(screen: screen, avoid: avoid), alignment: .leading)
                .offset(x: origin.x, y: origin.y)
            }
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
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
                    .truncationMode(.tail)
                Text(PisteFormat.startLine(difficulty: run.difficultyLabel, startAltitude: startAltitude))
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular, in: .capsule)
        .glassEffectTransition(.materialize)
    }
}

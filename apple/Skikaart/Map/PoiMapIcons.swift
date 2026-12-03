import SwiftUI
import UIKit

/// Ronde kaarticoontjes per soort plek (SF Symbol op een gekleurd rondje met rand),
/// geregistreerd in de MapLibre-stijl als `poi-<soort>` en ook gebruikt door de 3D-kaart.
enum PoiMapIcons {
    /// Moet gelijk lopen met `SHOWN_PLACES` in `apple/core/entry.ts`.
    static let kinds = [
        "restaurant",
        "hut",
        "cafe",
        "bar",
        "viewpoint",
        "peak",
        "toilets",
        "medical",
        "shelter",
        "parking",
        "shop",
        "info",
        "bus",
    ]

    /// Vaste schaal, zodat de afbeelding op elk scherm en in de 3D-kaart (pixelRatio 3) even groot is.
    static let scale: CGFloat = 3

    private static func mapSymbolName(for kind: String) -> String {
        switch kind {
        case "parking": return "parkingsign"
        case "info": return "info"
        case "shelter": return "house.fill"
        default: return PoiSymbol.systemName(for: kind)
        }
    }

    @MainActor
    static func image(for kind: String, diameter: CGFloat = 32, dark: Bool = false) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let fill = UIColor(PoiSymbol.color(for: kind, dark: dark))
        let ringColor = dark ? UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.96) : UIColor.white
        let innerHighlight = dark ? UIColor.white.withAlphaComponent(0.32) : nil
        let config = UIImage.SymbolConfiguration(pointSize: diameter * 0.42, weight: .bold)
        let symbol = UIImage(systemName: mapSymbolName(for: kind), withConfiguration: config)?
            .withTintColor(.white, renderingMode: .alwaysOriginal)

        return renderer.image { ctx in
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let cg = ctx.cgContext
            cg.setShadow(
                offset: CGSize(width: 0, height: 0.8),
                blur: dark ? 2.5 : 1.8,
                color: UIColor.black.withAlphaComponent(dark ? 0.55 : 0.30).cgColor
            )
            ringColor.setFill()
            UIBezierPath(ovalIn: outer).fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)

            let inner = outer.insetBy(dx: 2, dy: 2)
            fill.setFill()
            UIBezierPath(ovalIn: inner).fill()

            if let innerHighlight {
                innerHighlight.setStroke()
                let border = UIBezierPath(ovalIn: inner.insetBy(dx: 0.4, dy: 0.4))
                border.lineWidth = 0.8
                border.stroke()
            }

            if let symbol {
                let s = symbol.size
                symbol.draw(in: CGRect(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }

    /// Richtingpijltje op liftlijnen, afgestemd op lichte of donkere kaartstijl.
    @MainActor
    static func liftArrowImage(dark: Bool) -> UIImage {
        let size = CGSize(width: 14, height: 14)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let stroke = dark ? UIColor(red: 0.04, green: 0.06, blue: 0.09, alpha: 1) : UIColor.white
        let fill = dark
            ? UIColor(red: 0.88, green: 0.92, blue: 0.97, alpha: 1)
            : UIColor(red: 0.137, green: 0.165, blue: 0.20, alpha: 1)

        return renderer.image { _ in
            let path = UIBezierPath()
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: size.width * 0.28, y: size.height * 0.20))
            path.addLine(to: CGPoint(x: size.width * 0.80, y: size.height * 0.50))
            path.addLine(to: CGPoint(x: size.width * 0.28, y: size.height * 0.80))
            path.close()
            path.lineWidth = 2.6
            stroke.setStroke()
            path.stroke()
            fill.setFill()
            path.fill()
        }
    }
}

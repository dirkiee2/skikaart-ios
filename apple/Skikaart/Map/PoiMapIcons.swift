import SwiftUI
import UIKit

/// Ronde kaarticoontjes per soort plek (SF Symbol op een gekleurd rondje met witte rand),
/// geregistreerd in de MapLibre-stijl als `poi-<soort>` en ook gebruikt door de 3D-kaart.
enum PoiMapIcons {
    /// Moet gelijk lopen met `SHOWN_PLACES` in `apple/core/entry.ts`.
    static let kinds = ["restaurant", "hut", "cafe", "bar", "viewpoint", "peak", "toilets", "medical"]

    /// Vaste schaal, zodat de afbeelding op elk scherm en in de 3D-kaart (pixelRatio 3) even groot is.
    static let scale: CGFloat = 3

    @MainActor
    static func image(for kind: String, diameter: CGFloat = 30) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let fill = UIColor(PoiSymbol.color(for: kind))
        let config = UIImage.SymbolConfiguration(pointSize: diameter * 0.42, weight: .bold)
        let symbol = UIImage(systemName: PoiSymbol.systemName(for: kind), withConfiguration: config)?
            .withTintColor(.white, renderingMode: .alwaysOriginal)

        return renderer.image { ctx in
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let cg = ctx.cgContext
            cg.setShadow(offset: CGSize(width: 0, height: 0.5), blur: 1.5, color: UIColor.black.withAlphaComponent(0.3).cgColor)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: outer).fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            fill.setFill()
            UIBezierPath(ovalIn: outer.insetBy(dx: 2, dy: 2)).fill()
            if let symbol {
                let s = symbol.size
                symbol.draw(in: CGRect(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }
}

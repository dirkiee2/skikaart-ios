import SwiftUI

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xff) / 255.0
        let g = Double((value >> 8) & 0xff) / 255.0
        let b = Double(value & 0xff) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

/// Authentic pistebordje met zowel kleur als vorm (Europa, Noord-Amerika, Japan) — kleur is nooit het enige signaal.
struct PisteBadge: View {
    let label: String
    let colorHex: String
    let shape: String
    let accessibilityText: String

    var body: some View {
        ZStack {
            badgeShape
                .frame(width: 28, height: 28)
            if !shortText.isEmpty {
                Text(shortText)
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: 24)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var shortText: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count <= 4 ? trimmed : ""
    }

    @ViewBuilder
    private var badgeShape: some View {
        let fill = Color(hex: colorHex)
        switch shape {
        case "square":
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(fill)
        case "diamond":
            Rectangle()
                .fill(fill)
                .rotationEffect(.degrees(45))
                .scaleEffect(0.72)
        case "double-diamond":
            HStack(spacing: -4) {
                Rectangle().fill(fill).rotationEffect(.degrees(45)).frame(width: 12, height: 12)
                Rectangle().fill(fill).rotationEffect(.degrees(45)).frame(width: 12, height: 12)
            }
        default:
            Circle()
                .fill(fill)
        }
    }
}

enum PoiSymbol {
    static func systemName(for kind: String) -> String {
        switch kind {
        case "restaurant": return "fork.knife"
        case "hut": return "house.lodge.fill"
        case "cafe": return "cup.and.saucer.fill"
        case "bar": return "wineglass.fill"
        case "viewpoint": return "binoculars.fill"
        case "peak": return "mountain.2.fill"
        case "station": return "cablecar.fill"
        case "toilets": return "figure.dress.line.vertical.figure"
        case "parking": return "parkingsign.circle.fill"
        case "shop": return "bag.fill"
        case "medical": return "cross.case.fill"
        case "atm": return "banknote.fill"
        case "bus": return "bus.fill"
        case "lodging": return "bed.double.fill"
        case "info": return "info.circle.fill"
        default: return "mappin.circle.fill"
        }
    }

    static func color(for kind: String) -> Color {
        switch kind {
        case "restaurant", "hut", "cafe": return Color(hex: "#b5541d")
        case "bar": return Color(hex: "#7a3e9d")
        case "viewpoint": return Color(hex: "#2c4a70")
        case "toilets": return Color(hex: "#1a66d1")
        case "medical": return Color(hex: "#d8283a")
        default: return Color(hex: "#5b6b7c")
        }
    }
}

enum LiftSymbol {
    static func systemName(for liftType: String) -> String {
        switch liftType {
        case "cable_car", "gondola", "mixed_lift", "funicular":
            return "cablecar.fill"
        default:
            return "arrow.up.right"
        }
    }
}

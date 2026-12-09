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

    @Environment(\.colorScheme) private var colorScheme

    /// Zwarte pistes (in donkere modus krijgen ze een lichte rand of badge-omlijsting).
    static func isBlackPiste(_ colorHex: String) -> Bool {
        let lower = colorHex.lowercased()
        return lower == "#15191e" || lower == "#1f242c" || lower == "#000000"
    }

    private var isDarkBlackBadge: Bool {
        colorScheme == .dark && Self.isBlackPiste(colorHex)
    }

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
        let strokeColor: Color = isDarkBlackBadge ? .white.opacity(0.32) : .clear
        switch shape {
        case "square":
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(fill)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(strokeColor, lineWidth: 1)
                }
        case "diamond":
            Rectangle()
                .fill(fill)
                .overlay {
                    Rectangle().stroke(strokeColor, lineWidth: 1)
                }
                .rotationEffect(.degrees(45))
                .scaleEffect(0.72)
        case "double-diamond":
            HStack(spacing: -4) {
                Rectangle().fill(fill).overlay { Rectangle().stroke(strokeColor, lineWidth: 1) }.rotationEffect(.degrees(45)).frame(width: 12, height: 12)
                Rectangle().fill(fill).overlay { Rectangle().stroke(strokeColor, lineWidth: 1) }.rotationEffect(.degrees(45)).frame(width: 12, height: 12)
            }
        default:
            Circle()
                .fill(fill)
                .overlay {
                    Circle().stroke(strokeColor, lineWidth: 1)
                }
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
        case "shelter": return "house.fill"
        case "place": return "mappin.and.ellipse"
        default: return "mappin.circle.fill"
        }
    }

    static func color(for kind: String, dark: Bool = false) -> Color {
        switch kind {
        case "restaurant", "hut": return Color(hex: dark ? "#d96b27" : "#b5541d")
        case "cafe": return Color(hex: dark ? "#c97a2b" : "#a85c1b")
        case "bar": return Color(hex: dark ? "#9c59c9" : "#7a3e9d")
        case "viewpoint": return Color(hex: dark ? "#3f7fb8" : "#2c4a70")
        case "toilets": return Color(hex: dark ? "#3385ff" : "#1a66d1")
        case "medical": return Color(hex: dark ? "#f03e4f" : "#d8283a")
        case "parking": return Color(hex: dark ? "#457bb8" : "#356396")
        case "shop": return Color(hex: dark ? "#22a898" : "#19877b")
        case "bus": return Color(hex: dark ? "#647fd1" : "#4c63a6")
        case "info": return Color(hex: dark ? "#5c85b0" : "#46698c")
        case "shelter": return Color(hex: dark ? "#6e849c" : "#54687d")
        case "place": return Color(hex: dark ? "#60a5fa" : "#2c4a70")
        default: return Color(hex: dark ? "#7c8fa3" : "#5b6b7c")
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

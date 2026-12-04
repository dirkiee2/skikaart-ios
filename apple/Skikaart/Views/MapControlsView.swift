import SwiftUI

/// Zwevende kaartknoppen rechtsboven in één `GlassEffectContainer` met `glassEffectUnion` (Apple Kaarten-patroon).
struct MapControlsView: View {
    let hasCustomLayers: Bool
    let hasActiveArea: Bool
    let onLayers: () -> Void
    let onLocate: () -> Void
    let onRecenterArea: () -> Void
    let on3D: () -> Void

    @Namespace private var controlsNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    layersButton
                    locateButton
                }

                Button(action: on3D) {
                    Text("3D")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("3d", in: controlsNamespace)
                .accessibilityLabel("Bekijk de kaart in 3D")
                .accessibilityHint("Opent een 3D-weergave met reliëf van dit stuk kaart. Werkt alleen met internet.")
                .accessibilityIdentifier("map.3dButton")

                if hasActiveArea {
                    Button(action: onRecenterArea) {
                        Image(systemName: "scope")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("recenter", in: controlsNamespace)
                    .glassEffectTransition(.materialize)
                    .accessibilityLabel("Terug naar skigebied")
                    .accessibilityIdentifier("map.recenterButton")
                }
            }
        }
    }

    private var layersButton: some View {
        Button(action: onLayers) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "square.3.layers.3d.top.filled")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                if hasCustomLayers {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .offset(x: -7, y: 7)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contentShape(.rect(cornerRadius: 12))
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .glassEffectUnion(id: "controls", namespace: controlsNamespace)
        .glassEffectID("layers", in: controlsNamespace)
        .accessibilityLabel("Kaartlagen en weergave")
        .accessibilityIdentifier("map.layersButton")
    }

    private var locateButton: some View {
        Button(action: onLocate) {
            Image(systemName: "location.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contentShape(.rect(cornerRadius: 12))
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .glassEffectUnion(id: "controls", namespace: controlsNamespace)
        .glassEffectID("locate", in: controlsNamespace)
        .accessibilityLabel("Toon mijn locatie")
        .accessibilityIdentifier("map.locateButton")
    }
}

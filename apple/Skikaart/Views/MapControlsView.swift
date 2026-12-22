import SwiftUI

/// Zwevende kaartknoppen rechtsboven in één `GlassEffectContainer` met `glassEffectUnion` (Apple Kaarten-patroon).
struct MapControlsView: View {
    let hasCustomLayers: Bool
    let hasActiveArea: Bool
    let onLayers: () -> Void
    let onSafety: () -> Void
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

                Button(action: onSafety) {
                    Text("SOS").font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.red).frame(width: 50, height: 50).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("safety", in: controlsNamespace)
                .accessibilityLabel("SOS, hulp op de berg")
                .accessibilityHint("Toont noodnummers en je GPS-positie. Belt niemand bij openen.")
                .accessibilityIdentifier("map.safety")

                Button(action: on3D) {
                    Text("3D")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(width: 50, height: 50)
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
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 50, height: 50)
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
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 50, height: 50)
                if hasCustomLayers {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .offset(x: -7, y: 7)
                }
            }
            .frame(width: 50, height: 50)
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
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 50, height: 50)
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

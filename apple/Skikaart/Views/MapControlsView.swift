import SwiftUI

/// Zwevende kaartknoppen rechtsboven in één `GlassEffectContainer` met `glassEffectUnion` (Apple Kaarten-patroon).
struct MapControlsView: View {
    let isTracking: Bool
    let familyCount: Int
    let hasActiveArea: Bool
    let onTrack: () -> Void
    let onFamily: () -> Void
    let onLocate: () -> Void
    let onRecenterArea: () -> Void
    let on3D: () -> Void

    @Namespace private var controlsNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    trackButton
                    familyButton
                    locateButton
                }

                Button(action: on3D) {
                    Text("3D")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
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
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("recenter", in: controlsNamespace)
                    .glassEffectTransition(.materialize)
                    .accessibilityLabel("Terug naar skigebied")
                    .accessibilityIdentifier("map.recenterButton")
                }
            }
        }
    }

    @ViewBuilder
    private var trackButton: some View {
        let label = isTracking ? "Mijn skidag, bezig met opnemen" : "Mijn skidag"
        Button(action: onTrack) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isTracking ? SkikaartColor.danger : .primary)
                    .frame(width: 44, height: 44)
                if isTracking {
                    Circle()
                        .fill(SkikaartColor.danger)
                        .frame(width: 9, height: 9)
                        .offset(x: -7, y: 7)
                }
            }
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .glassEffectUnion(id: "controls", namespace: controlsNamespace)
        .glassEffectID("track", in: controlsNamespace)
        .accessibilityLabel(label)
        .accessibilityIdentifier("map.trackButton")
    }

    private var familyButton: some View {
        let label = familyCount > 0 ? "Familie, \(familyCount) op de kaart" : "Familie"
        return Button(action: onFamily) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                if familyCount > 0 {
                    Text("\(familyCount)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor, in: .capsule)
                        .offset(x: -4, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .glassEffectUnion(id: "controls", namespace: controlsNamespace)
        .glassEffectID("family", in: controlsNamespace)
        .accessibilityLabel(label)
        .accessibilityIdentifier("map.familyButton")
    }

    private var locateButton: some View {
        Button(action: onLocate) {
            Image(systemName: "location.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
        .glassEffectUnion(id: "controls", namespace: controlsNamespace)
        .glassEffectID("locate", in: controlsNamespace)
        .accessibilityLabel("Toon mijn locatie")
        .accessibilityIdentifier("map.locateButton")
    }
}

import SwiftUI
import UIKit

/// Zwevende glazen carrousel met pistekaartjes (stand B), met de ✕ en de filtermelding erboven.
/// De `GlassEffectContainer` blijft altijd staan; alleen het glas komt en gaat (zo werkt `.materialize`).
struct RunPickerCarousel: View {
    @Bindable var model: AppModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cardWidth: CGFloat = 260
    static let cardMinHeight: CGFloat = 104
    static let cardSpacing: CGFloat = 10

    private var isVisible: Bool { model.isRunPickerVisible }

    var body: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 4) {
                VStack(spacing: 8) {
                    if isVisible, let picker = model.runPicker {
                        topRow(picker)
                        RunPickerStrip(model: model, picker: picker)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: isVisible)
    }

    // MARK: - ✕ en filtermelding

    private func topRow(_ picker: RunPickerState) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if let notice = picker.filterNotice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: .capsule)
                    .glassEffectTransition(.materialize)
                    .accessibilityIdentifier("picker.filterNotice")
            }
            Spacer(minLength: 0)
            Button {
                model.closeRunPicker()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectTransition(.materialize)
            .accessibilityLabel("Sluit pistekiezer")
            .accessibilityIdentifier("picker.closeButton")
        }
        .padding(.horizontal, 16)
    }
}

/// De kaartjes zelf. Staat alleen in de boom zolang de kiezer zichtbaar is, zodat de scrollpositie
/// bij elke keer openen begint bij de gekozen piste en nooit de vorige sessie meeneemt.
private struct RunPickerStrip: View {
    @Bindable var model: AppModel
    let picker: RunPickerState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolledKey: String?
    @State private var containerWidth: CGFloat = 390

    init(model: AppModel, picker: RunPickerState) {
        self.model = model
        self.picker = picker
        _scrolledKey = State(initialValue: picker.selectedKey)
    }

    var body: some View {
        let byKey = Dictionary(model.runs.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let margin = max(0, (containerWidth - RunPickerCarousel.cardWidth) / 2)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: RunPickerCarousel.cardSpacing) {
                ForEach(picker.keys, id: \.self) { key in
                    if let run = byKey[key] {
                        RunPickerCard(
                            run: run,
                            startAltitude: model.runProfiles.cached(key).flatMap {
                                RunFillGeometry.startAltitude(series: $0.series, isArea: run.props.isArea)
                            },
                            isSelected: key == picker.selectedKey,
                            progress: model.runFill.progress
                        ) {
                            tapped(key, selected: picker.selectedKey)
                        }
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollIndicators(.hidden)
        // Alleen zo hoog als de kaartjes: een horizontale ScrollView is anders verticaal gretig en vult de hele overlay.
        .fixedSize(horizontal: false, vertical: true)
        .scrollClipDisabled()
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollPosition(id: $scrolledKey, anchor: .center)
        .onScrollPhaseChange { _, phase in
            // Pas bij het tot rust komen kiezen, niet bij elke piste die tijdens het vegen voorbijkomt.
            guard phase == .idle, let key = scrolledKey, key != model.runPicker?.selectedKey else { return }
            choose(key)
        }
        .onChange(of: model.runPicker?.selectedKey) { _, new in
            // Gekozen via de kaart of een deeplink: schuif mee, zonder haptiek.
            guard let new, new != scrolledKey else { return }
            withAnimation(reduceMotion ? nil : .snappy) { scrolledKey = new }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                if -value.translation.height > 40, abs(value.translation.height) > abs(value.translation.width) {
                    model.openRunDetailsFromPicker()
                }
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("picker.carousel")
        .accessibilityLabel(accessibilityLabel(picker, byKey: byKey))
        // Het kaartje dat in het midden staat; in rust is dat de gekozen piste.
        .accessibilityValue(byKey[scrolledKey ?? picker.selectedKey]?.displayTitle ?? "")
        .accessibilityAdjustableAction { direction in
            guard let index = picker.keys.firstIndex(of: picker.selectedKey) else { return }
            switch direction {
            case .increment where index + 1 < picker.keys.count:
                model.selectInRunPicker(picker.keys[index + 1])
            case .decrement where index > 0:
                model.selectInRunPicker(picker.keys[index - 1])
            default:
                break
            }
        }
        .accessibilityAction {
            model.openRunDetailsFromPicker()
        }
    }

    private func accessibilityLabel(_ picker: RunPickerState, byKey: [String: RunSummary]) -> String {
        guard let run = byKey[picker.selectedKey] else { return "Pistekiezer" }
        return PisteFormat.cardAccessibility(
            name: run.displayTitle,
            difficulty: run.difficultyLabel,
            lengthM: run.length,
            startAltitude: model.runProfiles.cached(run.key).flatMap {
                RunFillGeometry.startAltitude(series: $0.series, isArea: run.props.isArea)
            }
        )
    }

    private func choose(_ key: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.selectInRunPicker(key)
    }

    private func tapped(_ key: String, selected: String) {
        if key == selected {
            model.openRunDetailsFromPicker()
        } else {
            withAnimation(reduceMotion ? nil : .snappy) { scrolledKey = key }
            choose(key)
        }
    }
}

/// Eén pistekaartje. Het glas zit op het kaartje; de gedempte weergave van niet-gekozen kaartjes alleen op de inhoud.
private struct RunPickerCard: View {
    let run: RunSummary
    let startAltitude: Double?
    let isSelected: Bool
    let progress: RunFillProgress
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { Color(hex: run.colorHex) }

    private var strokeColor: Color {
        return PisteBadge.isBlackPiste(run.colorHex) && colorScheme == .dark ? Color(hex: "#9aa4b2") : tint
    }

    var body: some View {
        Button(action: action) {
            content
                .opacity(isSelected ? 1 : 0.75)
                .padding(14)
                .frame(width: RunPickerCarousel.cardWidth, alignment: .leading)
                .frame(minHeight: RunPickerCarousel.cardMinHeight, alignment: .topLeading)
                .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected ? .regular.tint(tint.opacity(0.18)).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 24)
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .scaleEffect(isSelected ? 1 : 0.95)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSelected)
        .glassEffectTransition(.materialize)
        .accessibilityHidden(true)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PisteBadge(
                    label: run.props.ref.isEmpty ? run.props.label : run.props.ref,
                    colorHex: run.colorHex,
                    shape: run.shape,
                    accessibilityText: run.difficultyLabel
                )
                Spacer(minLength: 0)
                Text(run.difficultyLabel.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(run.displayTitle)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            subtitle
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        if isSelected, progress.isPlaying, progress.key == run.key, let altitude = progress.altitude, let distance = progress.distance {
            let label = Font.system(size: 10, weight: .bold)
            let value = Font.system(size: 14, weight: .semibold).monospacedDigit()
            Text("\(Text(PisteFormat.altitude(altitude)).font(value)) \(Text("HOOGTE").font(label)) · \(Text(PisteFormat.length(distance)).font(value)) \(Text("AFSTAND").font(label))")
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else {
            Text(PisteFormat.cardSubtitle(lengthM: run.length, startAltitude: startAltitude))
                .font(.system(size: 14))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }
}

import AppIntents
import SwiftUI
import WidgetKit

extension Color {
    /// Pauzekleur voor widgets. Oranje is op een lichte achtergrond te licht om te lezen.
    static let widgetPaused = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.62, green: 0.31, blue: 0, alpha: 1)
    })
}

/// Rode stip tijdens de opname, pauzeteken als de skidag op pauze staat.
struct RecordingMark: View {
    let paused: Bool
    var pausedColor: Color = .orange

    var body: some View {
        if paused {
            Image(systemName: "pause.fill")
                .font(.caption2.weight(.bold))
                .foregroundStyle(pausedColor)
                .accessibilityLabel("Op pauze")
        } else {
            Circle()
                .fill(.red)
                .frame(width: 7, height: 7)
                .accessibilityLabel("Opname actief")
        }
    }
}

/// Pauzeert of hervat zonder de app te openen. Gebruikt op het toegangsscherm, in het Dynamic Island en in de widget.
struct PauseControl: View {
    let paused: Bool
    var iconOnly = false
    /// Op de donkere kaart van de Live Activity is de knop wit, in de widget volgt hij de tekstkleur.
    var tint: Color = .white
    var pausedTint: Color = .orange

    var body: some View {
        Group {
            if paused {
                Button(intent: ResumeSkiDayIntent()) { label("Hervat", symbol: "play.fill") }
                    .tint(pausedTint)
                    .accessibilityLabel("Hervat skidag")
            } else {
                Button(intent: PauseSkiDayIntent()) { label("Pauze", symbol: "pause.fill") }
                    .tint(tint)
                    .accessibilityLabel("Pauzeer skidag")
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .fixedSize()
    }

    @ViewBuilder private func label(_ title: String, symbol: String) -> some View {
        if iconOnly {
            Image(systemName: symbol)
        } else {
            Label(title, systemImage: symbol)
        }
    }
}

/// Widget "Mijn skidag" voor het beginscherm (klein en middel) en het toegangsscherm (rond, rechthoekig en één regel).
struct SkiDayWidgetContent: View {
    let family: WidgetFamily
    /// Alleen de skidag van vandaag. Oudere cijfers worden vooraf weggelaten.
    let day: SharedSkiDaySnapshot?

    private var active: SharedSkiDaySnapshot? {
        day.flatMap { $0.runCount > 0 || $0.displayMeters > 0 || $0.isRecording ? $0 : nil }
    }

    var body: some View {
        switch family {
        case .systemMedium: medium
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: small
        }
    }

    // MARK: Beginscherm

    @ViewBuilder private var small: some View {
        if let day = active {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "figure.skiing.downhill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.blue)
                        .widgetAccentable()
                    Text(day.pausedAt == nil ? "Skidag" : "Op pauze")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if day.isRecording { RecordingMark(paused: day.pausedAt != nil, pausedColor: .widgetPaused) }
                }
                Spacer(minLength: 0)
                Text(day.verticalMeters > 0 ? "\(day.verticalMeters) m ↓" : day.formattedDistance)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                Text(day.runCount > 0 ? "\(day.runCount) afd. · \(day.formattedDistance)" : "max \(day.topSpeedKmh) km/u")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .bottom, spacing: 4) {
                    Text(day.areaName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(day.isRecording ? 2 : 1)
                    Spacer(minLength: 0)
                    if day.isRecording {
                        PauseControl(paused: day.pausedAt != nil, iconOnly: true, tint: .primary, pausedTint: .widgetPaused)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.blue)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text("Mijn skidag")
                    .font(.headline)
                Text("Tik om je skidag te starten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var medium: some View {
        if let day = active {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.skiing.downhill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.blue)
                        .widgetAccentable()
                    Text(day.areaName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if day.isRecording, let start = day.startedAt {
                        RecordingMark(paused: day.pausedAt != nil, pausedColor: .widgetPaused)
                        SkiClock.timer(from: start, pausedAt: day.pausedAt)
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(day.pausedAt == nil ? .red : Color.widgetPaused)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 56, alignment: .trailing)
                    }
                }
                HStack(spacing: 12) {
                    stat("Afdalingen", "\(day.runCount)")
                    stat("Afstand", day.formattedDistance)
                    stat("Hoogte ↓", "\(day.verticalMeters) m")
                    stat("Top", "\(day.topSpeedKmh) km/u")
                }
                if day.isRecording || day.lastActivityLabel?.isEmpty == false {
                    HStack(spacing: 6) {
                        Text(footer(day))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if day.isRecording {
                            PauseControl(paused: day.pausedAt != nil, tint: .primary, pausedTint: .widgetPaused)
                        }
                    }
                }
            }
        } else {
            HStack(spacing: 14) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.blue)
                    .widgetAccentable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mijn skidag")
                        .font(.headline)
                    Text("Start je skidag om afdalingen, hoogtemeters en pistes bij te houden.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func footer(_ day: SharedSkiDaySnapshot) -> String {
        if day.pausedAt != nil { return "Op pauze" }
        guard let last = day.lastActivityLabel, !last.isEmpty else { return "Opname actief" }
        return "Laatste: \(last)"
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Toegangsscherm

    private var symbol: String { active?.pausedAt == nil ? "figure.skiing.downhill" : "pause.fill" }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                if let day = active {
                    Text("\(day.runCount)")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                } else {
                    Text("Start")
                        .font(.caption2.weight(.semibold))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(active.map { "\($0.runCount) afdalingen" + ($0.pausedAt == nil ? "" : ", op pauze") } ?? "Mijn skidag")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                if let day = active, day.isRecording, let start = day.startedAt {
                    SkiClock.timer(from: start, pausedAt: day.pausedAt).monospacedDigit()
                } else {
                    Text("Mijn skidag")
                }
            }
            .font(.headline)
            .widgetAccentable()
            .lineLimit(1)
            if let day = active {
                Text("\(day.runCount) afd. · \(day.formattedDistance)")
                    .monospacedDigit()
                    .lineLimit(1)
                Text(verbatim: day.pausedAt == nil ? "\(day.verticalMeters) m ↓ · max \(day.topSpeedKmh) km/u" : "Op pauze")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text("Tik om te starten")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inline: some View {
        Label(active.map { "\($0.runCount) afd. · \($0.formattedDistance)" } ?? "Mijn skidag", systemImage: symbol)
    }
}

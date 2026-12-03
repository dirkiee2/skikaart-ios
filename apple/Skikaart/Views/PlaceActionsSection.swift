import SwiftUI
import UIKit

/// Herbruikbare sectie bij een piste, lift of plek: ontmoetingspunt instellen/delen en op de dagplanning zetten.
struct PlaceActionsSection: View {
    @Bindable var model: AppModel
    let name: String
    let kind: String
    let lon: Double
    let lat: Double

    @State private var showMeetPicker = false
    @State private var selectedTime = ""
    @State private var feedbackMessage: String?
    @State private var meetShareText: String?

    private var quickTimes: [String] {
        let now = Date().addingTimeInterval(15 * 60)
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let baseMin = (comps.hour ?? 12) * 60 + ((comps.minute ?? 0) <= 30 ? 30 : 60)
        return (0..<5).map { idx in
            let total = baseMin + idx * 30
            return String(format: "%02d:%02d", (total / 60) % 24, total % 60)
        }
    }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Button {
                    if selectedTime.isEmpty { selectedTime = quickTimes.first ?? "12:30" }
                    showMeetPicker.toggle()
                    Task { await refreshMeetShare() }
                } label: {
                    Label("Ontmoetingspunt", systemImage: "mappin.and.ellipse")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(.primary)

                if model.family.state != nil {
                    Button {
                        Task {
                            if await model.family.addPlan(
                                label: name,
                                kind: kind,
                                lon: lon,
                                lat: lat,
                                areaId: model.activeArea?.id
                            ) {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                feedbackMessage = "\(name) staat op de dagplanning."
                            }
                        }
                    } label: {
                        Label("Dagplanning", systemImage: "checklist")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                }
            }
            .padding(.vertical, 2)

            if showMeetPicker {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Verzamelen om")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(quickTimes, id: \.self) { t in
                                timeChip(t)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    if model.family.state != nil {
                        Button {
                            let chosen = selectedTime.isEmpty ? (quickTimes.first ?? "12:30") : selectedTime
                            Task {
                                if await model.family.setMeet(
                                    name: name,
                                    lon: lon,
                                    lat: lat,
                                    time: chosen,
                                    areaId: model.activeArea?.id
                                ) {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    showMeetPicker = false
                                    feedbackMessage = "Ontmoetingspunt om \(chosen) gezet voor de familie."
                                }
                            }
                        } label: {
                            Text("Zet voor de familie")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                    }

                    if let meetShareText {
                        ShareLink(item: meetShareText) {
                            Label("Deel ontmoetingspunt", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                    }
                }
                .padding(.vertical, 4)
            }

            if let feedbackMessage {
                Label(feedbackMessage, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.ok)
            }
        }
    }

    @ViewBuilder
    private func timeChip(_ t: String) -> some View {
        let active = selectedTime == t
        if active {
            Button(t) {
                selectedTime = t
                Task { await refreshMeetShare() }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.small)
            .monospacedDigit()
            .accessibilityAddTraits(.isSelected)
        } else {
            Button(t) {
                UISelectionFeedbackGenerator().selectionChanged()
                selectedTime = t
                Task { await refreshMeetShare() }
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .controlSize(.small)
            .monospacedDigit()
        }
    }

    private func refreshMeetShare() async {
        guard let core = model.core else { return }
        let t = selectedTime.isEmpty ? (quickTimes.first ?? "12:30") : selectedTime
        let payload = SharedPayload(
            kind: "ontmoet",
            lon: lon,
            lat: lat,
            name: name,
            area: model.activeArea?.id,
            time: t
        )
        if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
            let areaName = model.activeArea?.n ?? ""
            meetShareText = "Verzamelen om \(t) bij \(name) (\(areaName)). Route en vertrektijd: \(url)"
        }
    }
}

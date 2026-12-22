import SwiftUI
import UIKit

/// Herbruikbare sectie bij een piste, lift of plek: ontmoetingspunt instellen/delen en op de dagplanning zetten.
struct PlaceActionsSection: View {
    @Bindable var model: AppModel
    let name: String
    let kind: String
    let lon: Double
    let lat: Double

    var canReturn = true
    @State private var showMeetPicker = false
    @State private var meetDate = Date().addingTimeInterval(30 * 60)
    @State private var savingMeet = false
    @State private var failed = false
    private var selectedTime: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: meetDate)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    @State private var feedbackMessage: String?
    @State private var meetShareText: String?

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Button {
                    if meetDate < Date() { meetDate = Date().addingTimeInterval(30 * 60) }
                    feedbackMessage = nil
                    showMeetPicker.toggle()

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
                                failed = false
                                feedbackMessage = "\(name) staat op de dagplanning."
                            } else {
                                failed = true
                                feedbackMessage = "Niet toegevoegd. Controleer je verbinding."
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

            if canReturn, let area = model.activeArea {
                ReturnPointControl(model: model, areaID: area.id,
                                   candidate: ReturnPoint(areaID: area.id, label: name, lon: lon, lat: lat))
                    .id(area.id)
            }
            if showMeetPicker {
                VStack(alignment: .leading, spacing: 10) {
                    DatePicker("Vandaag om", selection: $meetDate, displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("meet.time")
                    if !Calendar.current.isDateInToday(meetDate) || meetDate <= Date() {
                        Text("Kies een tijd later vandaag.")
                            .foregroundStyle(SkikaartColor.warn)
                    }

                    if model.family.state != nil {
                        Button {
                            guard meetDate > Date(), Calendar.current.isDateInToday(meetDate) else { return }
                            let chosen = selectedTime
                            feedbackMessage = nil
                            savingMeet = true
                            Task {
                                defer { savingMeet = false }
                                if await model.family.setMeet(
                                    name: name,
                                    lon: lon,
                                    lat: lat,
                                    time: chosen,
                                    areaId: model.activeArea?.id
                                ) {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    failed = false
                                    showMeetPicker = false
                                    feedbackMessage = "Ontmoetingspunt om \(chosen) gezet voor de familie."
                                } else {
                                    failed = true
                                    feedbackMessage = "Afspraak niet opgeslagen. Controleer je verbinding en probeer opnieuw."
                                }
                            }
                        } label: {
                            Text(savingMeet ? "Opslaan…" : "Zet voor de familie")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(savingMeet || meetDate <= Date() || !Calendar.current.isDateInToday(meetDate))
                    }

                    if let meetShareText, meetDate > Date(), Calendar.current.isDateInToday(meetDate) {
                        ShareLink(item: meetShareText) {
                            Label("Deel ontmoetingspunt", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                    }
                }
                .padding(.vertical, 4)
                .task(id: selectedTime) { await refreshMeetShare() }
            }

            if let feedbackMessage {
                Label(feedbackMessage, systemImage: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(failed ? SkikaartColor.warn : SkikaartColor.ok)
            }
        }
    }

    private func refreshMeetShare() async {
        guard let core = model.core else { return }
        meetShareText = nil
        let t = selectedTime
        let payload = SharedPayload(
            kind: "ontmoet",
            lon: lon,
            lat: lat,
            name: name,
            area: model.activeArea?.id,
            time: t
        )
        if let url = try? await core.sharedLink(base: AppConstants.webBase.absoluteString, payload: payload) {
            guard !Task.isCancelled, t == selectedTime else { return }
            let areaName = model.activeArea?.n ?? ""
            meetShareText = "Verzamelen om \(t) bij \(name) (\(areaName)). Route en vertrektijd: \(url)"
        }
    }
}

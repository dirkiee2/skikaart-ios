import SwiftUI

struct WorkoutPulse: View {
    let workout: SkiWorkout
    let now: Date

    var body: some View {
        if workout.running != nil {
            let current = workout.pulseAt.map { now.timeIntervalSince($0) < 60 } ?? false
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "heart.fill").foregroundStyle(.red)
                Text(current ? workout.pulse.map(String.init) ?? "–" : "–")
                    .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                Text("per minuut").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hartslag")
            .accessibilityValue(current ? workout.pulse.map { "\($0) per minuut" } ?? "Nog geen meting" : "Nog geen meting")
            .accessibilityIdentifier("watch.workout.pulse")
        }
    }
}

struct WorkoutControls: View {
    let workout: SkiWorkout
    let day: WatchSkiDay?
    @State private var stopping = false

    var body: some View {
        Group {
            if workout.saving {
                Text("Training bewaren…").font(.footnote)
            } else if workout.running != nil {
                Button("Stop alleen training") { stopping = true }
                    .accessibilityIdentifier("watch.workout.stop")
            } else if let day, day.workout == true, day.started != nil, day.paused == nil,
                      Calendar.current.isDateInToday(day.sent) {
                if workout.needsAccess {
                    Text("Geef Skikaart toegang om je skitraining te meten en te bewaren.").font(.footnote)
                    Button("Geef toegang") { Task { await workout.askAccess() } }
                        .accessibilityIdentifier("watch.workout.access")
                } else {
                    Button("Start training") { workout.startNow() }
                        .accessibilityIdentifier("watch.workout.start")
                }
            }
            if let notice = workout.notice {
                Text(notice).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("watch.workout.notice")
            }
        }
        .confirmationDialog("Training stoppen", isPresented: $stopping) {
            Button("Stop training", role: .destructive) { workout.stopOnly() }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Je iPhone blijft je skidag opnemen.")
        }
    }
}

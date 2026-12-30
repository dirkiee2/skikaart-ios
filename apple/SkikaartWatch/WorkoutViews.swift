import SwiftUI

struct WorkoutPulse: View {
    let workout: SkiWorkout
    let now: Date
    var id = "watch.workout.pulse"
    /// Alleen het hart en het getal, voor naast een ander cijfer.
    var compact = false

    var body: some View {
        if workout.running != nil {
            let current = workout.pulseAt.map { now.timeIntervalSince($0) < 60 } ?? false
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "heart.fill").foregroundStyle(.red)
                Text(current ? workout.pulse.map(String.init) ?? "–" : "–")
                    .font(.system(.title2, design: .rounded, weight: .semibold)).monospacedDigit()
                if !compact { Text("per minuut").font(.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hartslag")
            .accessibilityValue(current ? workout.pulse.map { "\($0) per minuut" } ?? "Nog geen meting" : "Nog geen meting")
            .accessibilityIdentifier(id)
        }
    }
}

struct WorkoutControls: View {
    let workout: SkiWorkout
    let day: WatchSkiDay?
    /// Het scherm eromheen vraagt om bevestiging. Aan deze knop bleef dat venster staan, omdat de knop bij het stoppen verdwijnt.
    let stop: () -> Void

    var body: some View {
        Group {
            if workout.saving {
                Text("Training bewaren…").font(.footnote)
            } else if workout.running != nil {
                Button("Stop alleen training", action: stop)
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
    }
}

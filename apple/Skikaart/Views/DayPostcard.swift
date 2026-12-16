import SwiftUI
import UIKit

/// Alleen samengevatte cijfers. Geen coördinaten, plaatsnaam, groep of tijdstippen in de afbeelding.
struct DayPostcard: Identifiable {
    let id = UUID()
    let date: String
    let distance: String
    let distanceLabel: String
    let duration: String
    let durationLabel: String
    let count: String
    let countLabel: String
    let hasRuns: Bool

    init(date: String, stats: DayStats) {
        self.date = date
        hasRuns = stats.skiMeters > 0 && !stats.runs.isEmpty
        distance = TrackAnalyzer.formatDistance(hasRuns ? stats.skiMeters : stats.totalMeters)
            .replacingOccurrences(of: ".", with: ",")
        distanceLabel = hasRuns ? "geskied" : "afgelegd"
        duration = TrackAnalyzer.formatDuration(hasRuns ? stats.skiSeconds : stats.totalSeconds)
        durationLabel = hasRuns ? "Op de latten" : "Duur"
        count = hasRuns ? String(stats.runs.count) : TrackAnalyzer.formatKmh(stats.effectiveTopSpeed)
        countLabel = hasRuns ? (stats.runs.count == 1 ? "Afdaling" : "Afdalingen") : "Topsnelheid"
    }

    var description: String {
        "\(date). \(distance) \(distanceLabel). \(countLabel) \(count). \(durationLabel) \(duration)."
    }
}

struct PostcardArt: View {
    let card: DayPostcard

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [Color(red: 0.02, green: 0.13, blue: 0.32),
                                    Color(red: 0.06, green: 0.33, blue: 0.72)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // Bergsilhouet achter de statistieken, met de piste als accent.
            ForEach(["Alpenpiste01", "Alpenpiste02", "Alpenpiste03"], id: \.self) { layer in
                Image(layer).renderingMode(.original).resizable()
                    .frame(width: 350, height: 350)
                    .offset(x: 70, y: 29)
                    .opacity(layer == "Alpenpiste03" ? 0.95 : 0.16)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    AlpenpisteMark().frame(width: 44, height: 44)
                    Text("Skikaart").font(.title2.bold())
                }
                Spacer()
                Text(card.date).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Text(card.distance)
                    .font(.system(size: 66, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                Text(card.distanceLabel).font(.title3.weight(.medium))
                Spacer()
                HStack {
                    metric(card.count, label: card.countLabel)
                    metric(card.duration, label: card.durationLabel)
                }
                .padding(18)
                .background(Color(red: 0.02, green: 0.11, blue: 0.27), in: .rect(cornerRadius: 20))
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .frame(width: 360, height: 450)
        .clipped()
        .dynamicTypeSize(.large)
    }

    private func metric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline)
            Text(value).font(.title2.bold()).minimumScaleFactor(0.72).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @MainActor func render() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

struct DayPostcardSheet: View {
    let card: DayPostcard
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let rendered {
                        Image(uiImage: rendered).resizable().scaledToFit()
                            .frame(maxWidth: 360)
                            .clipShape(.rect(cornerRadius: 24))
                            .accessibilityLabel(card.description)
                        Text("Je deelt alleen de datum en cijfers op deze afbeelding. Je locatie en GPS-spoor blijven privé.")
                            .font(.subheadline)
                        ShareLink(item: Image(uiImage: rendered), preview: SharePreview("Mijn skidag", image: Image(uiImage: rendered))) {
                            Label("Deel afbeelding", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("dayDetail.shareImage")
                    } else {
                        Text(card.description)
                        ShareLink(item: card.description)
                    }
                }
                .padding()
            }
            .navigationTitle("Deel je skidag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sluiten") { dismiss() }
                }
            }
            .onAppear { rendered = PostcardArt(card: card).render() }
        }
    }
}

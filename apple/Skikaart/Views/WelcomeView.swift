import SwiftUI

struct WelcomeView: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            if let err = model.errorMessage {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(SkikaartColor.warn)
                }
            }

            if !model.nearbyToUserAreas.isEmpty {
                Section("In de buurt") {
                    ForEach(model.nearbyToUserAreas) { entry in
                        Button {
                            model.openArea(entry.area)
                        } label: {
                            HStack {
                                AreaSummaryRow(area: entry.area)
                                Spacer(minLength: 8)
                                Text("\(Int(entry.km.rounded())) km")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                }
            }

            Section("Grootste skigebieden") {
                if model.isBootstrapping {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Skigebieden laden…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(model.biggestAreas) { area in
                        Button {
                            model.openArea(area)
                        } label: {
                            AreaSummaryRow(area: area)
                        }
                        .tint(.primary)
                    }
                }
            }

            Section {
                Text("Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap, ondergrond via OpenFreeMap.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 24)
    }
}

struct AreaSummaryRow: View {
    let area: SkiArea

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(area.n)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !area.r.isEmpty || !area.c.isEmpty {
                    Text([area.c, area.r].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text("\(Int(area.km.rounded())) km")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

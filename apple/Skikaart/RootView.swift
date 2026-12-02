import SwiftUI

struct RootView: View {
    let launchTarget: String?

    @State private var coreStatus: CoreStatus = .loading

    enum CoreStatus: Equatable {
        case loading
        case ready(demZoom: Int)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Native SwiftUI · Fase 0 & 1") {
                    statusRow
                    if let launchTarget, !launchTarget.isEmpty {
                        LabeledContent("Startdoel", value: launchTarget)
                    }
                    LabeledContent("Doel-iOS", value: "iOS 26.0+")
                }
            }
            .navigationTitle("Skikaart")
        }
        .task {
            await loadCore()
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch coreStatus {
        case .loading:
            HStack {
                ProgressView()
                Text("SkiCore laden…")
                    .foregroundStyle(.secondary)
            }
        case let .ready(demZoom):
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SkiCore gereed")
                        .font(.headline)
                    Text("JavaScriptCore actief · hoogtemodel zoom \(demZoom)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(SkikaartColor.ok)
            }
        case let .failed(message):
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SkiCore kon niet laden")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(SkikaartColor.danger)
            }
        }
    }

    private func loadCore() async {
        do {
            let core = try SkiCore()
            let zoom = try await core.demZoom()
            coreStatus = .ready(demZoom: zoom)
        } catch {
            coreStatus = .failed(error.localizedDescription)
        }
    }
}

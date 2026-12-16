import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Scannen met de Camera-app opent de bestaande uitnodigingsroute op een andere iPhone.
struct FamilyInviteView: View {
    let code: String
    @Environment(\.dismiss) private var dismiss

    private var qrImage: UIImage? {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data("skikaart://familie/\(code)".utf8)
        generator.correctionLevel = "M"
        guard let output = generator.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let image = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let image = qrImage {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 240)
                            .padding(36)
                            .background(.white, in: .rect(cornerRadius: 24))
                            .accessibilityLabel("Uitnodigingscode voor Skikaart")
                    }
                    Text(code)
                        .font(code.count > 7 ? .title3.bold().monospaced() : .largeTitle.bold().monospaced())
                        .textSelection(.enabled)
                    Text("Scan met de camera van een andere iPhone waarop Skikaart staat. Of vul deze code in bij Familie.")
                    Text("Iedereen met de code kan meedoen. Laat hem alleen aan je groep zien.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding()
            }
            .navigationTitle("Nodig familie uit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gereed") { dismiss() }
                }
            }
        }
    }
}

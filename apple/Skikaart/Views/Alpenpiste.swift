import SwiftUI

/// De drie ongewijzigde vectorlagen uit AppIcon.icon, ook bruikbaar buiten het beginscherm.
struct AlpenpisteMark: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.51, blue: 1), Color(red: 0.04, green: 0.21, blue: 0.59)],
                           startPoint: .top, endPoint: .bottom)
            ForEach(["Alpenpiste01", "Alpenpiste02", "Alpenpiste03"], id: \.self) { name in
                Image(name).renderingMode(.original).resizable().scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Eén startpunt op een leeg toestel. Geen toestemming nodig om een gebied te zoeken.
struct AreaWelcome: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AlpenpisteMark().frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Skikaart").font(.title2.bold())
                    Text("Waar ga je skiën?").font(.subheadline)
                }
            }
            Text("Kies je gebied en download de kaart op wifi. Dan vind je ook zonder bereik de pistes en liften.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                model.openSearch()
            } label: {
                Label("Zoek je skigebied", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("welcome.search")
        }
        .padding(.vertical, 6)
    }
}

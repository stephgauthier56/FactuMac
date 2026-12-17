import SwiftUI

/// Bandeau d'alerte de l'accueil quand le chiffre d'affaires approche ou dépasse un seuil (TVA, plafond micro).
/// Un clic ouvre la rubrique URSSAF, où se trouvent les jauges et le réglage des seuils de l'année.
struct BandeauSeuils: View {
    let alertes: [AlerteSeuil]
    let action: () -> Void

    @State private var survol = false

    var body: some View {
        if !alertes.isEmpty {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(alertes.indices, id: \.self) { i in
                        ligne(alertes[i])
                        if i < alertes.count - 1 { Divider() }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(couleur.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(couleur.opacity(survol ? 0.7 : 0.35))
                }
                .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .onHover { survol = $0 }
            .help("Voir les seuils et les jauges dans la rubrique URSSAF")
        }
    }

    /// Couleur de l'alerte la plus grave (les alertes arrivent triées).
    private var couleur: Color { Self.couleur(alertes.first?.niveau ?? .rythme) }

    private static func couleur(_ niveau: NiveauAlerteSeuil) -> Color {
        switch niveau {
        case .depasse: .red
        case .approche: .orange
        case .rythme: .blue
        }
    }

    private func ligne(_ a: AlerteSeuil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: a.niveau == .rythme ? "chart.line.uptrend.xyaxis" : "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(Self.couleur(a.niveau))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(a.titre).font(.headline)
                Text(a.explication)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
    }
}

import SwiftUI

extension View {
    /// Alerte affichée tant que `message` n'est pas vide ; « OK » l'efface.
    func alerteErreur(_ titre: String, message: Binding<String?>) -> some View {
        alert(titre, isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Petite étiquette colorée : statut d'un devis, règlement d'une facture…
struct Pastille: View {
    let texte: String
    let couleur: Color
    var petite = false

    var body: some View {
        Text(texte)
            .font(petite ? .caption2.weight(.semibold) : .caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, petite ? 1 : 2)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }
}

/// Progression vers un seuil, en pourcentage de ce seuil.
struct Jauge: View {
    let titre: String
    let valeur: Decimal
    let seuil: Decimal

    private var ratio: Double {
        guard seuil > 0 else { return 0 }
        return min(1, NSDecimalNumber(decimal: valeur / seuil).doubleValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(titre)
                Spacer()
                Text("\(Int(ratio * 100)) % de \(Montant.texte(seuil))").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            ProgressView(value: ratio)
                .tint(ratio >= 1 ? .red : ratio >= 0.85 ? .orange : .accentColor)
        }
    }
}

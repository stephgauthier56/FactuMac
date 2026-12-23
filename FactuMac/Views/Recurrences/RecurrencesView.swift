import SwiftUI
import SwiftData

/// Rubrique Factures récurrentes : les modèles, leur rythme et leur prochaine date.
struct RecurrencesView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(sort: \FactureRecurrente.prochaineDate) private var recurrences: [FactureRecurrente]

    @State private var selection: Set<FactureRecurrente.ID> = []
    @State private var aSupprimer: FactureRecurrente?

    /// Revenu mensuel moyen des modèles actifs.
    private var resume: String {
        let actives = recurrences.filter { $0.active && !$0.estTerminee }
        let mensuel = actives.reduce(Decimal(0)) { $0 + $1.totaux.prestations / Decimal($1.periodicite.mois) }
        return "\(actives.count) active\(actives.count > 1 ? "s" : "") · \(Montant.texte(Montant.arrondi(mensuel))) par mois en moyenne"
    }

    var body: some View {
        @Bindable var navigation = navigation
        NavigationStack {
            VStack(spacing: 0) {
                Table(recurrences, selection: $selection) {
                    TableColumn("Client") { r in Text(r.client?.nomAffiche ?? "Sans client") }
                    TableColumn("Objet") { r in Text(r.objet) }
                    TableColumn("Rythme") { r in Text(r.periodicite.libelle) }
                        .width(ideal: 110)
                    TableColumn("Prochaine") { r in
                        if r.active && !r.estTerminee {
                            Text(r.prochaineDate, format: .dateTime.day().month().year())
                        }
                    }
                    .width(ideal: 90)
                    TableColumn("Montant") { r in Text(Montant.texte(r.totaux.netAPayer)).monospacedDigit() }
                        .width(ideal: 100)
                    TableColumn("État") { r in EtatRecurrence(recurrence: r) }
                        .width(ideal: 100)
                }
                BarreResume(texte: resume)
            }
            .contextMenu(forSelectionType: FactureRecurrente.ID.self) { ids in
                if let r = unique(ids) {
                    Button("Ouvrir") { navigation.recurrenceOuverte = r }
                    if r.active {
                        Button("Suspendre") { r.active = false }
                    }
                    Divider()
                    Button("Supprimer…", role: .destructive) { aSupprimer = r }
                }
            } primaryAction: { ids in
                if let r = unique(ids) { navigation.recurrenceOuverte = r }
            }
            .overlay {
                if recurrences.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune facture récurrente", systemImage: Rubrique.recurrences.symbole)
                    } description: {
                        Text("Pour un forfait mensuel ou un hébergement annuel : FactuMac prépare le brouillon à la bonne date, il te reste à le vérifier et à l'émettre.")
                    } actions: {
                        Button("Nouvelle facture récurrente", action: nouvelle)
                    }
                }
            }
            .navigationTitle("Factures récurrentes")
            .toolbar {
                ToolbarItem {
                    Button(action: nouvelle) { Label("Nouvelle facture récurrente", systemImage: "plus") }
                        .keyboardShortcut("n", modifiers: .command)
                }
            }
            .navigationDestination(item: $navigation.recurrenceOuverte) { r in
                RecurrenceDetailView(recurrence: r)
            }
            .confirmationDialog("Supprimer cette facture récurrente ?", isPresented: Binding(
                get: { aSupprimer != nil }, set: { if !$0 { aSupprimer = nil } }
            ), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let r = aSupprimer { contexte.delete(r) }
                    selection.removeAll()
                    aSupprimer = nil
                }
            } message: {
                Text("Les factures déjà préparées ou émises sont conservées.")
            }
        }
    }

    private func unique(_ ids: Set<FactureRecurrente.ID>) -> FactureRecurrente? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return recurrences.first { $0.id == id }
    }

    private func nouvelle() {
        navigation.recurrenceOuverte = Recurrences.nouvelle(contexte: contexte)
    }
}

/// Pastille « Active », « Suspendue » ou « Terminée ».
struct EtatRecurrence: View {
    let recurrence: FactureRecurrente

    var body: some View {
        let (texte, couleur): (String, Color) = recurrence.estTerminee ? ("Terminée", .secondary)
            : recurrence.active ? ("Active", .green) : ("Suspendue", .orange)
        Text(texte)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }
}

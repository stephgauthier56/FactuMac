import SwiftUI
import SwiftData

struct DevisListeView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Devis.dateCreation, order: .reverse) private var tous: [Devis]

    @State private var selection: Set<Devis.ID> = []
    @State private var recherche = ""
    @State private var aSupprimer: [Devis] = []

    private var filtres: [Devis] {
        let t = recherche.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return tous }
        return tous.filter {
            ($0.numero ?? "").localizedCaseInsensitiveContains(t)
                || $0.nomClient.localizedCaseInsensitiveContains(t)
                || $0.objet.localizedCaseInsensitiveContains(t)
        }
    }

    var body: some View {
        @Bindable var navigation = navigation
        NavigationStack {
            Table(filtres, selection: $selection) {
                TableColumn("Numéro") { d in
                    Text(d.numero ?? "Brouillon")
                        .monospacedDigit()
                        .foregroundStyle(d.numero == nil ? .secondary : .primary)
                }
                .width(ideal: 110)
                TableColumn("Date") { d in
                    Text(d.numero == nil ? d.dateCreation : d.dateEmission, format: .dateTime.day().month().year())
                }
                .width(ideal: 90)
                TableColumn("Client") { d in Text(d.nomClient) }
                TableColumn("Objet") { d in Text(d.objet) }
                TableColumn("Total") { d in
                    Text(Montant.texte(d.totaux.total)).monospacedDigit()
                }
                .width(ideal: 100)
                TableColumn("Statut") { d in StatutDevisBadge(statut: d.statut) }
                    .width(ideal: 90)
            }
            .contextMenu(forSelectionType: Devis.ID.self) { ids in
                if let d = unique(ids) {
                    Button("Ouvrir") { navigation.devisOuvert = d }
                    Button("Dupliquer") {
                        navigation.devisOuvert = Conversion.dupliquer(d, entreprise: .courante(contexte), contexte: contexte)
                    }
                }
                let brouillons = tous.filter { ids.contains($0.id) && $0.statut == .brouillon && $0.numero == nil }
                if !brouillons.isEmpty {
                    Divider()
                    Button("Supprimer le brouillon…", role: .destructive) { aSupprimer = brouillons }
                }
            } primaryAction: { ids in
                if let d = unique(ids) { navigation.devisOuvert = d }
            }
            .overlay {
                if tous.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun devis", systemImage: "doc.text")
                    } actions: {
                        Button("Nouveau devis", action: nouveau)
                    }
                } else if filtres.isEmpty {
                    ContentUnavailableView.search(text: recherche)
                }
            }
            .searchable(text: $recherche, prompt: "Numéro, client, objet…")
            .navigationTitle("Devis")
            .toolbar {
                ToolbarItem {
                    Button(action: nouveau) { Label("Nouveau devis", systemImage: "plus") }
                        .keyboardShortcut("n", modifiers: .command)
                }
            }
            .navigationDestination(item: $navigation.devisOuvert) { d in
                DevisDetailView(devis: d)
            }
            .confirmationDialog("Supprimer ce brouillon ?", isPresented: Binding(
                get: { !aSupprimer.isEmpty }, set: { if !$0 { aSupprimer = [] } }
            ), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    for d in aSupprimer { contexte.delete(d) }
                    selection.removeAll()
                    aSupprimer = []
                }
            }
        }
    }

    private func unique(_ ids: Set<Devis.ID>) -> Devis? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return tous.first { $0.id == id }
    }

    private func nouveau() {
        let entreprise = Entreprise.courante(contexte)
        let d = Devis()
        d.validiteJours = entreprise.validiteDevisJours
        d.pourcentageAcompte = Decimal(entreprise.pourcentageAcompteDefaut)
        contexte.insert(d)
        d.ajouterLigne(.prestation)
        navigation.devisOuvert = d
    }
}

struct StatutDevisBadge: View {
    let statut: StatutDevis

    var body: some View {
        Text(statut.libelle)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }

    private var couleur: Color {
        switch statut {
        case .brouillon: .secondary
        case .envoye: .blue
        case .accepte: .green
        case .refuse: .red
        }
    }
}

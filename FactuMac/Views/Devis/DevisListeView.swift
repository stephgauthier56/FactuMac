import SwiftUI
import SwiftData

struct DevisListeView: View {
    enum Filtre: String, CaseIterable, Identifiable {
        case tous = "Tous", brouillons = "Brouillons", envoyes = "Envoyés", acceptes = "Acceptés", refuses = "Refusés"
        var id: Self { self }

        func garde(_ d: Devis) -> Bool {
            switch self {
            case .tous: true
            case .brouillons: d.statut == .brouillon
            case .envoyes: d.statut == .envoye
            case .acceptes: d.statut == .accepte
            case .refuses: d.statut == .refuse
            }
        }
    }

    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Devis.dateCreation, order: .reverse) private var tous: [Devis]

    @State private var selection: Set<Devis.ID> = []
    @State private var recherche = ""
    @State private var aSupprimer: [Devis] = []
    @State private var filtre: Filtre = .tous
    @State private var erreur: AlerteErreur?

    private var filtres: [Devis] {
        let t = recherche.trimmingCharacters(in: .whitespaces)
        return tous.filter(filtre.garde).filter {
            t.isEmpty || ($0.numero ?? "").localizedCaseInsensitiveContains(t)
                || $0.nomClient.localizedCaseInsensitiveContains(t)
                || $0.objet.localizedCaseInsensitiveContains(t)
        }
    }

    private func resume(_ liste: [Devis]) -> String {
        let n = liste.count
        let total = liste.reduce(Decimal(0)) { $0 + $1.totaux.total }
        return "\(n) devis · \(Montant.texte(total))"
    }

    var body: some View {
        @Bindable var navigation = navigation
        // Filtrage fait une seule fois par affichage.
        let liste = filtres
        NavigationStack {
            Table(liste, selection: $selection) {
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
                TableColumn("Statut") { d in StatutDevisBadge(statut: d.statut, expire: d.estExpire()) }
                    .width(ideal: 90)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { BarreResume(texte: resume(liste)) }
            .contextMenu(forSelectionType: Devis.ID.self) { ids in
                if let d = unique(ids) {
                    Button("Ouvrir") { navigation.devisOuvert = d }
                    if d.statut == .brouillon {
                        Button("Finaliser") { finaliser(d) }
                    }
                    if d.pdf != nil && d.statut != .brouillon {
                        Button("Envoyer par e-mail…") { envoyer(d) }
                    }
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
                } else if liste.isEmpty {
                    if recherche.isEmpty {
                        ContentUnavailableView("Aucun devis « \(filtre.rawValue.lowercased()) »", systemImage: "line.3.horizontal.decrease.circle")
                    } else {
                        ContentUnavailableView.search(text: recherche)
                    }
                }
            }
            .searchable(text: $recherche, prompt: "Numéro, client, objet…")
            .navigationTitle("Devis")
            .toolbar {
                ToolbarItem {
                    Picker("Filtre", selection: $filtre) {
                        ForEach(Filtre.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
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
            .alert("Action impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
                Button("OK") {}
            } message: {
                Text(erreur?.message ?? "")
            }
        }
    }

    private func finaliser(_ d: Devis) {
        do {
            try Emission.finaliser(d, entreprise: .courante(contexte), contexte: contexte)
        } catch {
            erreur = AlerteErreur(message: error.localizedDescription)
        }
    }

    private func envoyer(_ d: Devis) {
        do {
            try EnvoiCourriel.envoyer(devis: d, entreprise: .courante(contexte))
        } catch {
            erreur = AlerteErreur(message: error.localizedDescription)
        }
    }

    private func unique(_ ids: Set<Devis.ID>) -> Devis? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return tous.first { $0.id == id }
    }

    private func nouveau() {
        if UserDefaults.standard.object(forKey: Preferences.modeDebutant) as? Bool ?? true {
            navigation.nouveauDevisGuide(contexte: contexte)
        } else {
            navigation.devisOuvert = Creation.devis(contexte: contexte)
        }
    }
}

struct StatutDevisBadge: View {
    let statut: StatutDevis
    var expire = false

    var body: some View {
        Text(expire ? "Expiré" : statut.libelle)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }

    private var couleur: Color {
        if expire { return .orange }
        return switch statut {
        case .brouillon: .secondary
        case .envoye: .blue
        case .accepte: .green
        case .refuse: .red
        }
    }
}

/// Bandeau discret sous une liste : nombre d'éléments affichés et total.
struct BarreResume: View {
    let texte: String

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Text(texte)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .background(.bar)
    }
}

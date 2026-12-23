import SwiftUI
import SwiftData

struct FacturesListeView: View {
    enum Filtre: String, CaseIterable, Identifiable {
        case toutes = "Toutes", brouillons = "Brouillons", emises = "Émises"
        var id: Self { self }
    }

    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?
    @Query(sort: \Facture.dateCreation, order: .reverse) private var toutes: [Facture]

    @State private var selection: Set<Facture.ID> = []
    @State private var recherche = ""
    @State private var filtre: Filtre = .toutes
    @State private var aSupprimer: [Facture] = []
    @State private var saisie: Facture?
    @State private var aEmettre: Facture?
    @State private var erreur: AlerteErreur?

    private var filtrees: [Facture] {
        let t = recherche.trimmingCharacters(in: .whitespaces)
        return toutes
            .filter {
                switch filtre {
                case .toutes: true
                case .brouillons: !$0.estEmise
                case .emises: $0.estEmise
                }
            }
            .filter {
                t.isEmpty || ($0.numero ?? "").localizedCaseInsensitiveContains(t)
                    || $0.nomClient.localizedCaseInsensitiveContains(t)
                    || $0.objet.localizedCaseInsensitiveContains(t)
            }
            .sorted { a, b in
                // Brouillons en tête, puis numéros décroissants.
                if a.estEmise != b.estEmise { return !a.estEmise }
                return (a.numero ?? "") > (b.numero ?? "") || (a.numero == b.numero && a.dateCreation > b.dateCreation)
            }
    }

    private func resume(_ liste: [Facture]) -> String {
        let n = liste.count
        let total = liste.reduce(Decimal(0)) { $0 + ($1.type == .avoir ? -1 : 1) * $1.totaux.netAPayer }
        let du = liste.reduce(Decimal(0)) { $0 + $1.resteDu }
        var texte = "\(n) \(n > 1 ? "documents" : "document") · \(Montant.texte(total))"
        if du > 0 { texte += " · reste dû \(Montant.texte(du))" }
        return texte
    }

    /// Contrôle d'intégrité de la numérotation.
    private var anomalies: [String] {
        Numerotation.anomalies(toutes.compactMap { $0.estEmise ? $0.numero : nil })
    }

    var body: some View {
        @Bindable var navigation = navigation
        // Filtrage et tri faits une seule fois par affichage.
        let liste = filtrees
        let anomalies = anomalies
        NavigationStack {
            VStack(spacing: 0) {
                if !anomalies.isEmpty {
                    Label("Numérotation discontinue : \(anomalies.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.1))
                }
                Table(liste, selection: $selection) {
                    TableColumn("Numéro") { f in
                        Text(f.numero ?? "Brouillon")
                            .monospacedDigit()
                            .foregroundStyle(f.estEmise ? .primary : .secondary)
                    }
                    .width(ideal: 110)
                    TableColumn("Type") { f in Text(f.type.libelle) }
                        .width(ideal: 110)
                    TableColumn("Date") { f in
                        Text(f.estEmise ? f.dateEmission : f.dateCreation, format: .dateTime.day().month().year())
                    }
                    .width(ideal: 90)
                    TableColumn("Client") { f in Text(f.nomClient) }
                    TableColumn("Objet") { f in Text(f.objet) }
                    TableColumn("Montant") { f in
                        Text((f.type == .avoir ? "− " : "") + Montant.texte(f.totaux.netAPayer))
                            .monospacedDigit()
                    }
                    .width(ideal: 100)
                    TableColumn("Règlement") { f in
                        if f.estEmise { BadgeReglement(statut: f.statutReglement()) }
                    }
                    .width(ideal: 130)
                    TableColumn("Échéance") { f in
                        if f.estEmise && f.type != .avoir {
                            Text(f.dateEcheance, format: .dateTime.day().month().year())
                        }
                    }
                    .width(ideal: 90)
                }
                BarreResume(texte: resume(liste))
            }
            .contextMenu(forSelectionType: Facture.ID.self) { ids in
                if let f = unique(ids) {
                    Button("Ouvrir") { navigation.factureOuverte = f }
                    if !f.estEmise {
                        Button("Émettre…") { demanderEmission(f) }
                    }
                    if f.estEmise && f.pdf != nil {
                        Button("Envoyer par e-mail…") {
                            do { try EnvoiCourriel.envoyer(facture: f, entreprise: .courante(contexte)) }
                            catch { erreur = AlerteErreur(message: error.localizedDescription) }
                        }
                    }
                    Button("Dupliquer") { navigation.factureOuverte = Conversion.dupliquer(f, contexte: contexte) }
                    if f.type == .standard {
                        Button("Rendre récurrente…") { navigation.ouvrir(Recurrences.depuis(f, contexte: contexte)) }
                    }
                    if f.estEmise && f.resteDu > 0 {
                        Button("Encaisser…") { saisie = f }
                    }
                    if f.estEmise && f.type != .avoir {
                        Button("Créer un avoir") { navigation.factureOuverte = Conversion.avoir(depuis: f, contexte: contexte) }
                    }
                }
                let brouillons = toutes.filter { ids.contains($0.id) && !$0.estEmise }
                if !brouillons.isEmpty {
                    Divider()
                    Button("Supprimer le brouillon…", role: .destructive) { aSupprimer = brouillons }
                }
            } primaryAction: { ids in
                if let f = unique(ids) { navigation.factureOuverte = f }
            }
            .overlay {
                if toutes.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune facture", systemImage: "doc.richtext")
                    } description: {
                        Text("Créez une facture directement, ou depuis un devis accepté (acompte, solde).")
                    } actions: {
                        Button("Nouvelle facture", action: nouvelle)
                    }
                } else if liste.isEmpty {
                    ContentUnavailableView.search(text: recherche)
                }
            }
            .searchable(text: $recherche, prompt: "Numéro, client, objet…")
            .navigationTitle("Factures")
            .toolbar {
                ToolbarItem {
                    Picker("Filtre", selection: $filtre) {
                        ForEach(Filtre.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarItem {
                    Button(action: nouvelle) { Label("Nouvelle facture", systemImage: "plus") }
                        .keyboardShortcut("n", modifiers: .command)
                }
            }
            .sheet(item: $saisie) { SaisiePaiementView(facture: $0) }
            .navigationDestination(item: $navigation.factureOuverte) { f in
                FactureDetailView(facture: f)
            }
            .confirmationDialog("Supprimer ce brouillon ?", isPresented: Binding(
                get: { !aSupprimer.isEmpty }, set: { if !$0 { aSupprimer = [] } }
            ), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    for f in aSupprimer where !f.estEmise { contexte.delete(f) }
                    selection.removeAll()
                    aSupprimer = []
                }
            } message: {
                Text("Seuls les brouillons peuvent être supprimés. Une facture émise se corrige par un avoir.")
            }
            .confirmationDialog("Émettre \(aEmettre?.type == .avoir ? "cet avoir" : "cette facture") ?", isPresented: Binding(
                get: { aEmettre != nil }, set: { if !$0 { aEmettre = nil } }
            ), titleVisibility: .visible) {
                Button("Émettre") {
                    if let f = aEmettre {
                        Task {
                            do { try await EmissionFacture.emettre(f, contexte: contexte, stripe: stripe, superpdp: superpdp) }
                            catch { erreur = AlerteErreur(message: error.localizedDescription) }
                        }
                    }
                    aEmettre = nil
                }
            } message: {
                Text("Un numéro définitif lui sera attribué. Elle ne pourra plus être modifiée ni supprimée : une erreur se corrigera par un avoir.")
            }
            .alert("Action impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
                Button("OK") {}
            } message: {
                Text(erreur?.message ?? "")
            }
        }
    }

    private func unique(_ ids: Set<Facture.ID>) -> Facture? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return toutes.first { $0.id == id }
    }

    private func nouvelle() {
        if UserDefaults.standard.object(forKey: Preferences.modeDebutant) as? Bool ?? true {
            navigation.nouvelleFactureGuidee(contexte: contexte)
        } else {
            navigation.factureOuverte = Creation.facture(contexte: contexte)
        }
    }

    /// Vérifie que la facture est complète avant de demander confirmation.
    private func demanderEmission(_ f: Facture) {
        let p = Validation.problemes(facture: f, entreprise: .courante(contexte))
        if p.isEmpty { aEmettre = f } else { erreur = AlerteErreur(message: ErreurEmission.incomplet(p).localizedDescription) }
    }
}

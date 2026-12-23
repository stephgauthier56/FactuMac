import SwiftUI
import SwiftData

enum Rubrique: String, CaseIterable, Identifiable, Hashable {
    // Nouvelles rubriques à la fin : ⌘1 à ⌘9 gardent leur sens.
    case accueil, clients, catalogue, devis, factures, paiements, livreRecettes, urssaf, entreprise, achats, recurrences

    var id: Self { self }

    var titre: String {
        switch self {
        case .accueil: "Accueil"
        case .clients: "Clients"
        case .catalogue: "Catalogue"
        case .devis: "Devis"
        case .factures: "Factures"
        case .paiements: "Paiements"
        case .livreRecettes: "Livre de recettes"
        case .urssaf: "Déclaration URSSAF"
        case .entreprise: "Mon entreprise"
        case .achats: "Registre des achats"
        case .recurrences: "Factures récurrentes"
        }
    }

    var symbole: String {
        switch self {
        case .accueil: "house"
        case .clients: "person.2"
        case .catalogue: "shippingbox"
        case .devis: "doc.text"
        case .factures: "doc.richtext"
        case .paiements: "eurosign.circle"
        case .livreRecettes: "book.closed"
        case .urssaf: "building.columns"
        case .entreprise: "briefcase"
        case .achats: "cart"
        case .recurrences: "arrow.triangle.2.circlepath"
        }
    }

    /// Raccourci clavier : ⌘1 à ⌘9 pour les neuf premières rubriques, ⌘0 pour la dixième.
    var raccourci: KeyEquivalent? {
        let rang = (Rubrique.allCases.firstIndex(of: self) ?? 0) + 1
        guard rang <= 10 else { return nil }
        return KeyEquivalent(Character(String(rang % 10)))
    }
}

/// État de navigation partagé, pour ouvrir une facture depuis un devis par exemple.
@Observable
final class Navigation {
    /// L'app s'ouvre sur le tableau de bord.
    var rubrique: Rubrique? = .accueil
    var devisOuvert: Devis?
    var factureOuverte: Facture?
    var recurrenceOuverte: FactureRecurrente?

    func ouvrir(_ facture: Facture) {
        rubrique = .factures
        factureOuverte = facture
    }

    func ouvrir(_ devis: Devis) {
        rubrique = .devis
        devisOuvert = devis
    }

    func ouvrir(_ recurrence: FactureRecurrente) {
        rubrique = .recurrences
        recurrenceOuverte = recurrence
    }

    /// Parcours pas à pas en cours (mode débutant) ; la barre latérale est masquée pendant ce temps.
    var assistant: Assistant?
    /// « Mode avancé » : la fenêtre rétablit d'abord la barre latérale, puis ouvre le brouillon dans le formulaire
    /// complet. Ouvert plus tôt, son affichage serait annulé par le changement de colonnes.
    var modeAvanceDemande = false
    /// Rubrique demandée par le menu « Aller » : la fenêtre ferme d'abord le parcours en cours.
    var demande: Rubrique?

    @MainActor func nouvelleFactureGuidee(pour client: Client? = nil, contexte: ModelContext) {
        let f = Creation.facture(pour: client, contexte: contexte)
        // Réponse habituelle préparée : prestation sur le mois en cours.
        let cal = Calendar.current
        if let mois = cal.dateInterval(of: .month, for: Date()) {
            f.debutPrestation = mois.start
            f.finPrestation = cal.date(byAdding: .day, value: -1, to: mois.end)
        }
        assistant = Assistant(document: .facture(f), etapeInitiale: client == nil ? 1 : 2)
    }

    @MainActor func nouveauDevisGuide(pour client: Client? = nil, contexte: ModelContext) {
        assistant = Assistant(document: .devis(Creation.devis(pour: client, contexte: contexte)), etapeInitiale: client == nil ? 1 : 2)
    }

    /// Reprend un brouillon dans le parcours, à la première étape incomplète.
    /// Acomptes, soldes et avoirs ont leurs propres règles : ils s'ouvrent dans le formulaire complet.
    @MainActor func reprendre(_ document: DocumentAssistant) {
        if case .facture(let f) = document, f.type != .standard {
            ouvrir(f)
            return
        }
        assistant = Assistant(document: document, etapeInitiale: document.etapeDeReprise)
    }

    /// Ferme le parcours pas à pas ; un brouillon resté vide est supprimé.
    @MainActor func fermerAssistant(contexte: ModelContext) {
        assistant?.document.supprimerSiVide(contexte: contexte)
        assistant = nil
    }
}

extension FocusedValues {
    @Entry var navigation: Navigation?
}

/// Menu « Aller » : ⌘1 à ⌘9 pour passer d'une rubrique à l'autre.
struct CommandesNavigation: Commands {
    @FocusedValue(\.navigation) private var navigation

    var body: some Commands {
        CommandMenu("Aller") {
            ForEach(Rubrique.allCases) { r in
                if let touche = r.raccourci {
                    Button(r.titre) { navigation?.demande = r }
                        .keyboardShortcut(touche, modifiers: .command)
                        .disabled(navigation == nil)
                } else {
                    Button(r.titre) { navigation?.demande = r }
                        .disabled(navigation == nil)
                }
            }
        }
    }
}

struct ContentView: View {
    @State private var navigation = Navigation()
    @State private var stripe = EtatStripe()
    @State private var superpdp = EtatSuperPDP()
    @Environment(GestionBases.self) private var bases
    @Environment(\.coffreStripe) private var coffreStripe
    @Environment(\.coffreSuperPDP) private var coffreSuperPDP
    @Environment(\.serviceStripe) private var serviceStripe
    @Environment(\.serviceSuperPDP) private var serviceSuperPDP
    @Environment(\.modelContext) private var contexte
    @Query(filter: #Predicate<Facture> { $0.estEmise }) private var facturesEmises: [Facture]
    @Query(filter: #Predicate<Devis> { $0.statutRaw == "envoye" }) private var devisEnvoyes: [Devis]
    @Query(filter: #Predicate<FactureRecurrente> { $0.active }) private var recurrencesActives: [FactureRecurrente]
    @Query private var entreprises: [Entreprise]
    @AppStorage(Rappels.preference) private var rappelsActifs = false
    @State private var erreurRecurrences: String?

    /// Pastilles de la barre latérale : factures à encaisser, devis en attente de réponse.
    private struct Pastilles {
        var paiements = 0
        var devis = 0

        func nombre(_ r: Rubrique) -> Int {
            switch r {
            case .paiements: paiements
            case .devis: devis
            default: 0
            }
        }
    }

    private var pastilles: Pastilles {
        Pastilles(paiements: facturesEmises.filter(\.estAEncaisser).count, devis: devisEnvoyes.count)
    }

    /// Rappels à programmer dans macOS ; recalculés dès qu'une facture est payée, relancée ou émise.
    /// Pas pour une base de démonstration : ses factures sont fictives.
    private var rappels: PlanRappels {
        guard rappelsActifs else { return PlanRappels(actifs: false, liste: []) }
        guard !bases.courante.estDemo else { return PlanRappels(actifs: true, liste: []) }
        return PlanRappels(actifs: true, liste: Rappels.plan(factures: facturesEmises, recurrences: recurrencesActives,
                                                             regles: ReglesRelance(entreprises.first), base: bases.courante.id))
    }

    private struct PlanRappels: Equatable {
        let actifs: Bool
        let liste: [Rappel]
    }

    private func preparerRecurrences() {
        do { try Recurrences.preparer(contexte: contexte) }
        catch { erreurRecurrences = error.localizedDescription }
    }

    /// Couleur des libellés choisie pour la base ouverte, sinon couleurs du système.
    private var couleurLibelles: Color? { Color(hex: bases.courante.couleur) }

    @State private var colonnes: NavigationSplitViewVisibility = .all

    var body: some View {
        // Compté une fois par affichage, et non deux fois par ligne de la barre latérale.
        let pastilles = pastilles
        NavigationSplitView(columnVisibility: $colonnes) {
            List(selection: $navigation.rubrique) {
                ligne(.accueil, pastilles)
                Section("Ventes") {
                    ForEach([Rubrique.clients, .catalogue, .devis, .factures, .recurrences]) { ligne($0, pastilles) }
                }
                Section("Suivi") {
                    ForEach([Rubrique.paiements, .achats, .livreRecettes, .urssaf]) { ligne($0, pastilles) }
                }
                Section("Réglages") {
                    ligne(.entreprise, pastilles)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    SelecteurBase()
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            if let assistant = navigation.assistant {
                AssistantView(assistant: assistant)
                    .id(assistant.id)
            } else {
                detail
            }
        }
        .onChange(of: navigation.assistant?.id) { _, id in
            withAnimation { colonnes = id == nil ? .all : .detailOnly }
        }
        .onChange(of: navigation.modeAvanceDemande) { _, demande in
            guard demande, let document = navigation.assistant?.document else { return }
            navigation.modeAvanceDemande = false
            withAnimation { colonnes = .all }
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                guard navigation.assistant != nil else { return }
                navigation.assistant = nil
                switch document {
                case .facture(let f): navigation.ouvrir(f)
                case .devis(let d): navigation.ouvrir(d)
                }
            }
        }
        .onChange(of: navigation.rubrique) {
            // Rubrique choisie dans la barre latérale pendant un parcours : on le quitte.
            if navigation.assistant != nil { navigation.fermerAssistant(contexte: contexte) }
        }
        .onChange(of: navigation.demande) { _, r in
            guard let r else { return }
            navigation.fermerAssistant(contexte: contexte)
            navigation.rubrique = r
            navigation.demande = nil
        }
        .environment(navigation)
        .environment(stripe)
        .environment(superpdp)
        .focusedSceneValue(\.navigation, navigation)
        .task(id: rappels) {
            let plan = rappels
            if plan.actifs { await Rappels.programmer(plan.liste, base: bases.courante.id, bases: bases.bases.map(\.id)) }
        }
        .task {
            preparerRecurrences()
            // Paiements par carte reçus depuis la dernière ouverture.
            stripe.charger(base: bases.courante, coffre: coffreStripe, service: serviceStripe)
            superpdp.charger(base: bases.courante, coffre: coffreSuperPDP, service: serviceSuperPDP)
            await stripe.synchroniser(contexte: contexte)
            await TauxDistants.actualiser(contexte: contexte)
            // Factures à transmettre, statuts, encaissements et factures fournisseurs reçues.
            await superpdp.synchroniser(contexte: contexte)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            preparerRecurrences()
            Task {
                await stripe.synchroniser(contexte: contexte, forcer: false)
                await superpdp.synchroniser(contexte: contexte, forcer: false)
            }
        }
        .alert("Factures récurrentes", isPresented: Binding(get: { erreurRecurrences != nil }, set: { if !$0 { erreurRecurrences = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreurRecurrences ?? "")
        }
        .alert("Paiements par carte", isPresented: Binding(
            get: { !stripe.avertissements.isEmpty }, set: { if !$0 { stripe.avertissements = [] } }
        )) {
            Button("OK") {}
        } message: {
            Text(stripe.avertissements.joined(separator: "\n\n"))
        }
        .alert("Facture électronique", isPresented: Binding(
            get: { stripe.avertissements.isEmpty && !superpdp.avertissements.isEmpty },
            set: { if !$0 { superpdp.avertissements = [] } }
        )) {
            Button("OK") {}
        } message: {
            Text(superpdp.avertissements.joined(separator: "\n\n"))
        }
    }

    @ViewBuilder private var detail: some View {
        Group {
            switch navigation.rubrique {
            case .accueil?:
                AccueilView()
            case .clients?:
                ClientsView()
            case .catalogue?:
                CatalogueView()
            case .devis?:
                DevisListeView()
            case .factures?:
                FacturesListeView()
            case .paiements?:
                PaiementsView()
            case .livreRecettes?:
                LivreRecettesView()
            case .urssaf?:
                URSSAFView()
            case .entreprise?:
                EntrepriseView()
            case .achats?:
                AchatsView()
            case .recurrences?:
                RecurrencesView()
            case nil:
                ContentUnavailableView("Choisissez une rubrique", systemImage: "sidebar.left")
            }
        }
    }

    private func ligne(_ r: Rubrique, _ pastilles: Pastilles) -> some View {
        let n = pastilles.nombre(r)
        return Label {
            Text(r.titre)
        } icon: {
            IconeRubrique(symbole: r.symbole, couleur: couleurLibelles)
        }
        .foregroundStyle(couleurLibelles ?? .primary)
        .badge(n)
        .help(aide(r, n))
        .tag(r)
    }

    private func aide(_ r: Rubrique, _ n: Int) -> String {
        switch r {
        case .paiements where n > 0: return n > 1 ? "\(n) factures à encaisser" : "1 facture à encaisser"
        case .devis where n > 0: return n > 1 ? "\(n) devis en attente de réponse" : "1 devis en attente de réponse"
        default: return r.raccourci.map { "\(r.titre) (⌘\(String($0.character)))" } ?? r.titre
        }
    }
}

/// Icône de la barre latérale : colorée, mais blanche sur la ligne sélectionnée pour rester visible.
private struct IconeRubrique: View {
    let symbole: String
    let couleur: Color?
    @Environment(\.backgroundProminence) private var fond

    var body: some View {
        Image(systemName: symbole)
            .foregroundStyle(fond == .increased ? AnyShapeStyle(.white)
                             : couleur.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
    }
}

#Preview {
    ContentView()
        .environment(try! GestionBases(dossier: .temporaryDirectory.appending(path: "apercu")))
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

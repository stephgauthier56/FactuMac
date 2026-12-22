import SwiftUI
import SwiftData

// MARK: - Étape 1 : pour qui ?

struct EtapeClient: View {
    let document: DocumentAssistant
    let choisi: () -> Void

    @Query private var clients: [Client]
    @State private var recherche = ""
    @State private var creation = false

    /// Clients récents d'abord (dernier document), puis par nom.
    private var proposes: [Client] {
        func dernier(_ c: Client) -> Date {
            (c.factures.map(\.dateCreation) + c.devis.map(\.dateCreation)).max() ?? c.dateCreation
        }
        let t = recherche.trimmingCharacters(in: .whitespaces)
        let chiffres = IdentifiantsEntreprise.chiffres(t)
        let tries = clients.sorted { dernier($0) > dernier($1) }
        guard !t.isEmpty else { return Array(tries.prefix(6)) }
        return tries.filter {
            $0.nomAffiche.localizedCaseInsensitiveContains(t) || $0.nomContact.localizedCaseInsensitiveContains(t)
                || $0.ville.localizedCaseInsensitiveContains(t) || (!chiffres.isEmpty && $0.siret.contains(chiffres))
        }
    }

    var body: some View {
        QuestionAssistant(question: document.estDevis ? "Pour qui est ce devis ?" : "Pour qui est cette facture ?",
                          aide: "Choisis ton client. Son adresse sera reprise automatiquement.")
        TextField("Chercher un client", text: $recherche, prompt: Text("Tape un nom, une ville ou un SIRET"))
            .textFieldStyle(.roundedBorder)
            .font(.title3)
            .controlSize(.large)
        if !clients.isEmpty {
            Text(recherche.isEmpty ? "Tes clients récents" : "Résultats")
                .font(.callout).foregroundStyle(.secondary)
        }
        VStack(spacing: 10) {
            ForEach(proposes) { c in
                CarteChoix(titre: c.nomAffiche,
                           detail: detail(c), choisi: document.client === c) {
                    document.client = c
                    choisi()
                }
            }
            if proposes.isEmpty {
                Text(clients.isEmpty ? "Tu n'as pas encore de client : ajoute le premier ci-dessous." : "Aucun client ne correspond.")
                    .foregroundStyle(.secondary)
            }
        }
        Button {
            creation = true
        } label: {
            Label("C'est un nouveau client (son SIRET suffit)", systemImage: "plus.circle")
                .font(.title3)
        }
        .buttonStyle(.link)
        .sheet(isPresented: $creation) {
            ClientFormView(client: nil, siretInitial: siretTape) { nouveau in
                document.client = nouveau
            }
        }
    }

    /// Le SIRET tapé dans la recherche, s'il est valide : inutile de le retaper dans la fiche du nouveau client.
    private var siretTape: String {
        IdentifiantsEntreprise.estSIRETValide(recherche) ? IdentifiantsEntreprise.chiffres(recherche) : ""
    }

    private func detail(_ c: Client) -> String {
        var parties: [String] = []
        if c.type == .particulier { parties.append("Particulier") }
        if !c.ville.isEmpty { parties.append(c.ville) }
        if let derniere = c.factures.filter(\.estEmise).map(\.dateEmission).max() {
            parties.append("dernière facture le \(derniere.formatted(.dateTime.day().month(.wide)))")
        }
        return parties.joined(separator: " · ")
    }
}

// MARK: - Étape 2 : quoi ?

struct EtapePrestations: View {
    let document: DocumentAssistant

    @Environment(\.modelContext) private var contexte
    @Query(filter: #Predicate<Article> { !$0.archive }, sort: \Article.reference) private var articles: [Article]
    @State private var aide = false

    /// Articles les plus utilisés d'abord (dans les documents existants). Calculé une seule fois à l'ouverture
    /// de l'étape : l'ordre ne doit pas bouger quand on en choisit un.
    @State private var habituels: [Article] = []

    private func classerHabituels() -> [Article] {
        let utilises = articles.filter { $0.type != .debours }
        let lignes = (try? contexte.fetch(FetchDescriptor<Ligne>())) ?? []
        let compte = Dictionary(grouping: lignes, by: { Catalogue.normaliser($0.referenceArticle) }).mapValues(\.count)
        return Array(utilises.sorted { compte[Catalogue.normaliser($0.reference), default: 0] > compte[Catalogue.normaliser($1.reference), default: 0] }.prefix(6))
    }

    private var lignes: [Ligne] { document.lignes }

    var body: some View {
        QuestionAssistant(question: document.estDevis ? "Que proposes-tu à ce client ?" : "Qu'as-tu fait pour ce client ?",
                          aide: articles.isEmpty ? "Décris ta prestation et indique son prix."
                                                 : "Choisis dans ta liste. Le prix est déjà rempli, tu peux le changer.")
            .onAppear { habituels = classerHabituels() }
        if !habituels.isEmpty {
            Text("Tes prestations habituelles").font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(habituels) { a in
                    CarteChoix(titre: a.designation, detail: "\(a.unite.isEmpty ? "" : a.unite + " · ")\(Montant.texte(a.prixUnitaire))",
                               choisi: lignes.contains { Catalogue.normaliser($0.referenceArticle) == Catalogue.normaliser(a.reference) }) {
                        choisir(a)
                    }
                }
            }
        }

        if !lignes.isEmpty {
            Text(document.estDevis ? "Ce que tu proposes" : "Ce que tu factures").font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 10) {
                ForEach(lignes) { l in
                    LigneAssistant(ligne: l, seule: lignes.count == 1) {
                        document.supprimer(l, contexte: contexte)
                    }
                }
            }
        }

        HStack(spacing: 20) {
            Button { document.ajouter(.prestation) } label: { Label("Ajouter une prestation", systemImage: "plus") }
            Button { document.ajouter(.frais) } label: { Label("Refacturer un achat", systemImage: "cart") }
                .help("Une licence ou un hébergement acheté à ton nom et refacturé au client")
            Button { aide = true } label: { Image(systemName: "questionmark.circle") }
                .accessibilityLabel("Explication")
                .popover(isPresented: $aide, arrowEdge: .bottom) {
                    Text("« Refacturer un achat » sert pour une licence ou un hébergement que tu as payé à ton nom : il compte dans ton chiffre d'affaires.\n\nPour un achat fait au nom du client avec son accord écrit (débours), passe par le mode avancé.")
                        .frame(width: 320, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding()
                }
        }
        .buttonStyle(.link)
        .font(.body)
    }

    private func choisir(_ a: Article) {
        if let existante = lignes.first(where: { Catalogue.normaliser($0.referenceArticle) == Catalogue.normaliser(a.reference) }) {
            existante.quantite += 1
            return
        }
        let vide = lignes.first { $0.designation.trimmingCharacters(in: .whitespaces).isEmpty && $0.prixUnitaire == 0 }
        (vide ?? document.ajouter(a.type)).appliquer(a)
    }
}

/// Une ligne, en grand : désignation, quantité avec − et +, prix, montant.
private struct LigneAssistant: View {
    @Bindable var ligne: Ligne
    let seule: Bool
    let supprimer: () -> Void
    @Query private var entreprises: [Entreprise]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Désignation", text: $ligne.designation, prompt: Text((ligne.categorie ?? entreprises.first?.activite) == .vente ? "Décris ce que tu vends" : "Décris la prestation"))
                    .textFieldStyle(.plain)
                    .font(.title3.weight(.semibold))
                if ligne.type == .frais {
                    Text("achat refacturé").font(.caption).foregroundStyle(.secondary)
                }
                Button(role: .destructive, action: supprimer) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Retirer cette ligne")
                    .help("Retirer cette ligne")
            }
            if let e = entreprises.first, ChoixActivite.estUtile(ligne.categorie, entreprise: e) {
                ChoixActivite(categorieRaw: $ligne.categorieRaw, entreprise: e)
            }
            // Sur une ligne si la place suffit, sinon quantité puis prix en dessous.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { quantite; Spacer(minLength: 12); prix }
                VStack(spacing: 10) {
                    HStack(spacing: 12) { quantite; Spacer(minLength: 0) }
                    HStack(spacing: 12) { prix; Spacer(minLength: 0) }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)) }
    }

    @ViewBuilder private var quantite: some View {
        Text(ligne.unite.isEmpty ? "Quantité" : "Nombre (\(ligne.unite))").foregroundStyle(.secondary).fixedSize()
        Button { if ligne.quantite > 1 { ligne.quantite -= 1 } } label: {
            Image(systemName: "minus").frame(width: 28, height: 28)
        }
        .accessibilityLabel("Un de moins")
        .disabled(ligne.quantite <= 1)
        Text(ligne.quantite.formatted()).font(.title3.weight(.bold)).monospacedDigit().frame(minWidth: 30)
        Button { ligne.quantite += 1 } label: {
            Image(systemName: "plus").frame(width: 28, height: 28)
        }
        .accessibilityLabel("Un de plus")
    }

    @ViewBuilder private var prix: some View {
        Text("Prix").foregroundStyle(.secondary).fixedSize()
        TextField("Prix", value: $ligne.prixUnitaire, format: Montant.style)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 110)
        Text(Montant.texte(ligne.montant))
            .font(.title3.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 100, alignment: .trailing)
    }
}

// MARK: - Étape 3 (facture) : quand ?

struct EtapeDatesFacture: View {
    @Bindable var facture: Facture

    enum ChoixDate { case aujourdhui, ceMois, moisDernier, jour }
    @State private var choix: ChoixDate = .ceMois

    private let cal = Calendar.current

    var body: some View {
        QuestionAssistant(question: "Les dates", aide: "Deux questions rapides, réponses déjà préparées.")
        VStack(alignment: .leading, spacing: 12) {
            Text("Quand as-tu fait ce travail ?").font(.title3.weight(.semibold))
            FlowPastilles {
                PastilleChoix(titre: "Aujourd'hui", choisi: choix == .aujourdhui) { appliquer(.aujourdhui) }
                PastilleChoix(titre: "Ce mois-ci (\(nomMois(Date())))", choisi: choix == .ceMois) { appliquer(.ceMois) }
                PastilleChoix(titre: "Le mois dernier (\(nomMois(cal.date(byAdding: .month, value: -1, to: Date())!)))",
                              choisi: choix == .moisDernier) { appliquer(.moisDernier) }
                PastilleChoix(titre: "Un jour précis…", choisi: choix == .jour) { appliquer(.jour) }
            }
            if choix == .jour {
                DatePicker("Jour de la prestation", selection: $facture.debutPrestation, displayedComponents: .date)
                    .datePickerStyle(.field)
                    .fixedSize()
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Quand dois-tu être payé ?").font(.title3.weight(.semibold))
            FlowPastilles {
                ForEach([0, 15, 30], id: \.self) { j in
                    PastilleChoix(titre: j == 0 ? "Dès réception" : "Sous \(j) jours", choisi: facture.delaiPaiementJours == j) {
                        facture.delaiPaiementJours = j
                    }
                }
            }
            Text("Soit \(TexteAssistant.echeance(facture)), si tu la valides aujourd'hui.")
                .foregroundStyle(.secondary)
        }
        EncadreAssistant(texte: "Les réponses habituelles sont déjà cochées. Si elles te conviennent, appuie simplement sur Suivant.")
            .onAppear(perform: lireChoix)
    }

    private func nomMois(_ d: Date) -> String {
        d.formatted(.dateTime.month(.wide).locale(TexteAssistant.francais))
    }

    private func bornesMois(decalage: Int) -> (Date, Date) {
        let debut = cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: decalage, to: Date())!)!.start
        let fin = cal.date(byAdding: .day, value: -1, to: cal.date(byAdding: .month, value: 1, to: debut)!)!
        return (debut, fin)
    }

    private func appliquer(_ c: ChoixDate) {
        choix = c
        switch c {
        case .aujourdhui:
            facture.debutPrestation = cal.startOfDay(for: Date())
            facture.finPrestation = nil
        case .ceMois, .moisDernier:
            let (d, f) = bornesMois(decalage: c == .ceMois ? 0 : -1)
            facture.debutPrestation = d
            facture.finPrestation = f
        case .jour:
            facture.finPrestation = nil
        }
    }

    /// Retrouve le choix d'après les dates du brouillon (un nouveau brouillon est préparé sur « ce mois-ci »).
    private func lireChoix() {
        for (c, decalage) in [(ChoixDate.ceMois, 0), (.moisDernier, -1)] {
            let (d, f) = bornesMois(decalage: decalage)
            if let fin = facture.finPrestation, cal.isDate(facture.debutPrestation, inSameDayAs: d), cal.isDate(fin, inSameDayAs: f) {
                choix = c
                return
            }
        }
        choix = facture.finPrestation == nil && cal.isDateInToday(facture.debutPrestation) ? .aujourdhui : .jour
    }
}

// MARK: - Étape 3 (devis) : conditions

struct EtapeConditionsDevis: View {
    @Bindable var devis: Devis

    var body: some View {
        QuestionAssistant(question: "Les conditions", aide: "Trois réglages, déjà préparés avec tes habitudes.")
        VStack(alignment: .leading, spacing: 12) {
            Text("Combien de temps ton offre reste-t-elle valable ?").font(.title3.weight(.semibold))
            FlowPastilles {
                ForEach([15, 30, 60], id: \.self) { j in
                    PastilleChoix(titre: "\(j) jours", choisi: devis.validiteJours == j) { devis.validiteJours = j }
                }
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Demandes-tu un acompte à la signature ?").font(.title3.weight(.semibold))
            FlowPastilles {
                ForEach([0, 30, 50], id: \.self) { p in
                    PastilleChoix(titre: p == 0 ? "Non" : "\(p) %", choisi: devis.pourcentageAcompte == Decimal(p)) {
                        devis.pourcentageAcompte = Decimal(p)
                    }
                }
            }
            if devis.pourcentageAcompte > 0 {
                Text("Soit \(Montant.texte(devis.montantAcompteDemande)) à payer à la signature.").foregroundStyle(.secondary)
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Dans quel délai peux-tu le faire ? (facultatif)").font(.title3.weight(.semibold))
            TextField("Délai", text: $devis.delaiExecution, prompt: Text("Ex. 4 semaines après acceptation"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .frame(maxWidth: 420)
        }
    }
}

/// Pastilles alignées qui passent à la ligne si la place manque.
struct FlowPastilles<Contenu: View>: View {
    @ViewBuilder let contenu: () -> Contenu

    var body: some View {
        MiseEnLigne(espace: 10) { contenu() }
    }
}

/// Place les éléments à la suite, et passe à la ligne quand la largeur est atteinte.
private struct MiseEnLigne: Layout {
    let espace: CGFloat

    private func placer(_ vues: Subviews, largeur: CGFloat) -> (points: [CGPoint], taille: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, hauteurLigne: CGFloat = 0, largeurMax: CGFloat = 0
        for v in vues {
            let t = v.sizeThatFits(.unspecified)
            if x > 0, x + t.width > largeur {
                x = 0
                y += hauteurLigne + espace
                hauteurLigne = 0
            }
            points.append(CGPoint(x: x, y: y))
            largeurMax = max(largeurMax, x + t.width)
            x += t.width + espace
            hauteurLigne = max(hauteurLigne, t.height)
        }
        return (points, CGSize(width: largeurMax, height: y + hauteurLigne))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        placer(subviews, largeur: proposal.width ?? .infinity).taille
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, placer(subviews, largeur: bounds.width).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
}

// MARK: - Étape 4 : on vérifie

struct EtapeVerification: View {
    let document: DocumentAssistant
    let entreprise: Entreprise
    let allerA: (Int) -> Void
    let apercu: () -> Void
    let modifierClient: () -> Void
    let ouvrirEntreprise: () -> Void

    var body: some View {
        let problemes = document.problemes(entreprise)
        QuestionAssistant(question: "Tout est bon ?", aide: "Relis en 10 secondes. « Modifier » te ramène à la bonne étape.")
        VStack(spacing: 0) {
            ligne("Pour **\(document.client?.nomAffiche ?? "?")**\(ville)", etape: 1)
            Divider()
            ligne(prestations, etape: 2)
            Divider()
            ligne(conditions, etape: 3)
            Divider()
            HStack(spacing: 12) {
                Image(systemName: problemes.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.title2)
                    .foregroundStyle(problemes.isEmpty ? .green : .orange)
                Text(problemes.isEmpty ? "Mentions obligatoires : toutes présentes" : "Il manque quelques informations")
                    .font(.title3)
                Spacer()
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)) }

        if !problemes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(problemes, id: \.self) { p in
                    Label(p, systemImage: "arrow.right.circle").foregroundStyle(.primary)
                }
                HStack(spacing: 16) {
                    if problemes.contains(where: { $0.contains("client") }) && document.client != nil {
                        Button("Compléter la fiche du client", action: modifierClient)
                    }
                    if problemes.contains(where: { $0.contains("Mon entreprise") }) {
                        Button("Compléter Mon entreprise", action: ouvrirEntreprise)
                    }
                }
                .buttonStyle(.link)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }

        Button(action: apercu) {
            Label("Voir \(document.estDevis ? "le devis" : "la facture") comme le client", systemImage: "eye")
                .padding(.horizontal, 6).padding(.vertical, 3)
        }
        .controlSize(.large)

        EncadreAssistant(texte: document.estDevis
                         ? "Après la validation, le devis reçoit son numéro et peut être envoyé. Tant qu'il n'est pas accepté, tu pourras encore le modifier."
                         : "Après la validation, la facture reçoit son numéro et ne peut plus être modifiée. En cas d'erreur, pas de panique : un avoir l'annule.",
                         symbole: "lightbulb", couleur: .orange)
    }

    private var ville: String {
        guard let v = document.client?.ville, !v.isEmpty else { return "" }
        return ", à \(v)"
    }

    private var prestations: String {
        let l = document.lignes
        let noms = l.prefix(2).map { "**\($0.designation)**" }.joined(separator: " et ")
        return l.count > 2 ? "\(noms) et \(l.count - 2) autre\(l.count > 3 ? "s" : "")" : noms
    }

    private var conditions: String {
        switch document {
        case .facture(let f):
            "\(TexteAssistant.periode(f)) · **\(Montant.texte(f.totaux.netAPayer))** à payer \(TexteAssistant.echeance(f))"
        case .devis(let d):
            "**\(Montant.texte(d.totaux.total))**, valable \(d.validiteJours) jours"
                + (d.pourcentageAcompte > 0 ? ", acompte de \(d.pourcentageAcompte.formatted()) %" : ", sans acompte")
        }
    }

    private func ligne(_ texte: String, etape: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle").font(.title2).foregroundStyle(.green)
            Text(.init(texte)).font(.title3)
            Spacer()
            Button("Modifier") { allerA(etape) }.buttonStyle(.link)
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Étape 5 : c'est fait

struct EtapeTerminee: View {
    let document: DocumentAssistant
    let envoyer: () -> Void
    let enregistrer: () -> Void
    let accueil: () -> Void
    let encore: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green)
            VStack(spacing: 8) {
                Text(document.estDevis ? "Bravo, ton devis est prêt !" : "Bravo, ta facture est prête !")
                    .font(.system(size: 30, weight: .bold))
                Text("\(document.numero ?? "") · \(document.client?.nomAffiche ?? "") · \(Montant.texte(document.total))")
                    .font(.title3).foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                Button(action: envoyer) {
                    Label("L'envoyer par e-mail", systemImage: "envelope")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                Button(action: enregistrer) {
                    Label("Enregistrer le PDF sur le Mac", systemImage: "arrow.down.doc")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .controlSize(.large)
            }
            .frame(width: 420)
            EncadreAssistant(texte: document.estDevis
                             ? "Quand le client répond, ouvre le devis et indique « Accepté » : FactuMac te proposera de faire la facture."
                             : "Tu n'as rien à retenir : si elle n'est pas payée à l'échéance, elle apparaîtra sur l'accueil avec un bouton pour relancer le client.",
                             symbole: "bell")
                .frame(width: 560)
            HStack(spacing: 28) {
                Button("Retour à l'accueil", action: accueil)
                Button(document.estDevis ? "Faire un autre devis" : "Faire une autre facture", action: encore)
            }
            .buttonStyle(.link)
            .font(.title3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }
}

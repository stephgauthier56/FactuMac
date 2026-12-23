import Foundation

/// Chiffres du tableau de bord d'accueil, calculés à partir des données de la base.
struct TableauDeBord {
    let jour: Date
    let calendrier: Calendar
    let paiements: [Paiement]
    let factures: [Facture]
    let devis: [Devis]

    /// Listes calculées une seule fois : l'accueil les consulte plusieurs fois à chaque affichage.
    let aEncaisser: [Facture]
    let enRetard: [Facture]
    /// Factures en retard dont la relance est due, selon les réglages de l'entreprise.
    let aRelancer: [Facture]
    let devisARelancer: [Devis]

    init(jour: Date = Date(), calendrier: Calendar = .current, paiements: [Paiement], factures: [Facture], devis: [Devis],
         regles: ReglesRelance = .defaut) {
        self.jour = jour
        self.calendrier = calendrier
        self.paiements = paiements
        self.factures = factures
        self.devis = devis

        let aEncaisser = Facture.aEncaisser(factures)
        self.aEncaisser = aEncaisser
        let enRetard = aEncaisser.filter { $0.statutReglement(au: jour) == .enRetard }
        self.enRetard = enRetard
        aRelancer = enRetard.filter { $0.estARelancer(regles, au: jour, calendrier: calendrier) }
        // Devis envoyés sans réponse : expirés d'abord, puis les plus anciens.
        devisARelancer = devis.filter { $0.statut == .envoye }
            .map { ($0, $0.estExpire(au: jour)) }
            .sorted { a, b in a.1 != b.1 ? a.1 : a.0.dateEmission < b.0.dateEmission }
            .map(\.0)
    }

    var annee: Int { calendrier.component(.year, from: jour) }

    // MARK: Recettes

    /// Recettes encaissées (hors débours) entre deux dates, fin exclue.
    func recettes(du debut: Date, au fin: Date) -> Decimal {
        paiements.filter { $0.date >= debut && $0.date < fin }.reduce(0) { $0 + $1.recette }
    }

    /// Recettes de l'année par catégorie d'activité.
    var ventilationAnnee: VentilationCA {
        let fin = calendrier.date(byAdding: .year, value: 1, to: debutAnnee)!
        return paiements.filter { $0.date >= debutAnnee && $0.date < fin }.reduce(VentilationCA()) { $0 + $1.ventilation }
    }

    var debutMois: Date { calendrier.dateInterval(of: .month, for: jour)!.start }
    var debutAnnee: Date { calendrier.dateInterval(of: .year, for: jour)!.start }

    var recettesMois: Decimal {
        recettes(du: debutMois, au: calendrier.date(byAdding: .month, value: 1, to: debutMois)!)
    }

    /// Même période du mois précédent (du 1er au même quantième), pour une comparaison juste.
    var recettesMoisPrecedentADate: Decimal {
        let debut = calendrier.date(byAdding: .month, value: -1, to: debutMois)!
        let fin = calendrier.date(byAdding: .month, value: -1, to: calendrier.startOfDay(for: jour))!
        return recettes(du: debut, au: calendrier.date(byAdding: .day, value: 1, to: fin)!)
    }

    var recettesAnnee: Decimal {
        recettes(du: debutAnnee, au: calendrier.date(byAdding: .year, value: 1, to: debutAnnee)!)
    }

    /// Recettes de chaque mois de l'année en cours (12 valeurs).
    var recettesMensuelles: [(mois: Date, recettes: Decimal)] {
        (0..<12).map { i in
            let debut = calendrier.date(byAdding: .month, value: i, to: debutAnnee)!
            return (debut, recettes(du: debut, au: calendrier.date(byAdding: .month, value: 1, to: debut)!))
        }
    }

    // MARK: Factures

    var totalDu: Decimal { aEncaisser.reduce(0) { $0 + $1.resteDu } }
    var totalRetard: Decimal { enRetard.reduce(0) { $0 + $1.resteDu } }

    // MARK: Devis

    /// Devis acceptés pour lesquels aucune facture de solde (ou facture complète) n'existe encore.
    var devisAFacturer: [Devis] {
        devis.filter { d in
            d.statut == .accepte && !d.factures.contains { $0.type == .solde || $0.type == .standard }
        }
        .sorted { ($0.dateAcceptation ?? $0.dateEmission) < ($1.dateAcceptation ?? $1.dateEmission) }
    }

    // MARK: Brouillons

    var brouillonsDevis: [Devis] { devis.filter { $0.statut == .brouillon } }
    var brouillonsFactures: [Facture] { factures.filter { !$0.estEmise } }

    // MARK: URSSAF

    /// Prochaine déclaration à faire : la plus ancienne période terminée non déclarée, sinon la période en cours.
    func prochaineDeclaration(periodicite: PeriodiciteURSSAF, declarees: Set<String>, debutActivite: Date?) -> PeriodeURSSAF? {
        // Sans date de début d'activité ni encaissement, seule la période en cours compte.
        guard let depart = debutActivite ?? paiements.map(\.date).min() else {
            return PeriodeURSSAF.periodes(annee: annee, periodicite: periodicite, calendrier: calendrier).first { $0.contient(jour) }
        }
        let debut: Date? = calendrier.startOfDay(for: depart)
        let periodes = [annee - 1, annee]
            .flatMap { PeriodeURSSAF.periodes(annee: $0, periodicite: periodicite, calendrier: calendrier) }
            .filter { debut == nil || $0.fin > debut! }
        if let enAttente = periodes.first(where: { $0.fin <= jour && !declarees.contains($0.cle) }) {
            return enAttente
        }
        return periodes.first { $0.contient(jour) }
    }

    func ventilation(sur periode: PeriodeURSSAF) -> VentilationCA {
        CalculURSSAF.ventilation(paiements, periode: periode)
    }

    // MARK: Seuils (franchise de TVA, plafond micro)

    /// Recettes de l'année projetées au 31 décembre au rythme actuel ; nil en début d'année, trop tôt pour être fiable.
    var projectionAnnee: Decimal? { projection(recettesAnnee) }

    private func projection(_ recettes: Decimal) -> Decimal? {
        let ecoules = (calendrier.dateComponents([.day], from: debutAnnee, to: calendrier.startOfDay(for: jour)).day ?? 0) + 1
        let total = calendrier.range(of: .day, in: .year, for: jour)?.count ?? 365
        guard ecoules >= TableauDeBord.joursAvantProjection, ecoules < total else { return nil }
        return Montant.arrondi(recettes * Decimal(total) / Decimal(ecoules))
    }

    static let joursAvantProjection = 90

    /// Alertes à afficher sur l'accueil, de la plus grave à la moins grave.
    /// Une seule alerte par sujet : la TVA (franchise ou seuil majoré) et le plafond micro.
    func alertesSeuils(franchiseTVA: Decimal, majoreTVA: Decimal, plafondMicro: Decimal, pourcentage: Decimal) -> [AlerteSeuil] {
        alertesSeuils([GroupeSeuils(portee: .ensemble, chiffreAffaires: recettesAnnee, franchiseTVA: franchiseTVA,
                                    majoreTVA: majoreTVA, plafondMicro: plafondMicro)], pourcentage: pourcentage)
    }

    /// En activité mixte, chaque sujet a deux seuils (total et part des services) : on montre le plus préoccupant.
    func alertesSeuils(_ groupes: [GroupeSeuils], pourcentage: Decimal) -> [AlerteSeuil] {
        let toutes = groupes.flatMap { alertes($0, pourcentage: pourcentage) }
        func pire(_ estDuSujet: (AlerteSeuil) -> Bool) -> AlerteSeuil? {
            toutes.filter(estDuSujet).max { ($0.niveau.gravite, $0.pourcentage) < ($1.niveau.gravite, $1.pourcentage) }
        }
        return [pire { $0.seuil != .plafondMicro }, pire { $0.seuil == .plafondMicro }].compactMap { $0 }
            .enumerated().sorted { ($1.element.niveau.gravite, $0.offset) < ($0.element.niveau.gravite, $1.offset) }.map(\.element)
    }

    private func alertes(_ groupe: GroupeSeuils, pourcentage: Decimal) -> [AlerteSeuil] {
        let ca = groupe.chiffreAffaires
        let majoreTVA = groupe.majoreTVA
        let projection = self.projection(ca)
        let part = min(max(pourcentage, 0), 100) / 100

        func alerte(_ seuil: SeuilFiscal, montant: Decimal) -> AlerteSeuil? {
            guard montant > 0 else { return nil }
            let niveau: NiveauAlerteSeuil
            if ca > montant { niveau = .depasse }
            else if ca >= montant * part { niveau = .approche }
            else if let projection, projection > montant { niveau = .rythme }
            else { return nil }
            return AlerteSeuil(seuil: seuil, niveau: niveau, montantSeuil: montant, chiffreAffaires: ca, projection: projection,
                               portee: groupe.portee)
        }

        var alertes: [AlerteSeuil] = []
        if let a = (ca > majoreTVA && majoreTVA > 0 ? alerte(.majoreTVA, montant: majoreTVA) : nil) ?? alerte(.franchiseTVA, montant: groupe.franchiseTVA) {
            alertes.append(a)
        }
        if let a = alerte(.plafondMicro, montant: groupe.plafondMicro) { alertes.append(a) }
        return alertes
    }

    func alertesSeuils(_ p: ParametresFiscaux, activite: CategorieActivite = .liberal) -> [AlerteSeuil] {
        alertesSeuils(GroupeSeuils.groupes(ventilationAnnee, parametres: p, activite: activite), pourcentage: p.pourcentageAlerteSeuil)
    }

    // MARK: Tâche du jour (mode débutant)

    /// Ce qui demande une action, du plus urgent au moins urgent.
    func taches(periodicite: PeriodiciteURSSAF, declarees: Set<String>, debutActivite: Date?) -> [Tache] {
        var t: [Tache] = aRelancer.map { .relance($0) }
        if let p = prochaineDeclaration(periodicite: periodicite, declarees: declarees, debutActivite: debutActivite),
           p.fin <= jour, !declarees.contains(p.cle) {
            t.append(.urssaf(p, retard: calendrier.startOfDay(for: jour) > p.echeance))
        }
        t += devisARelancer.filter { $0.estExpire(au: jour) }.map { .devisExpire($0) }
        t += devisAFacturer.map { .aFacturer($0) }
        t += brouillonsFactures.sorted { $0.dateCreation > $1.dateCreation }.map { .brouillonFacture($0) }
        t += brouillonsDevis.sorted { $0.dateCreation > $1.dateCreation }.map { .brouillonDevis($0) }
        // Une déclaration en retard passe avant tout.
        if let i = t.firstIndex(where: { if case .urssaf(_, true) = $0 { true } else { false } }) {
            t.insert(t.remove(at: i), at: 0)
        }
        return t
    }
}

/// Une action proposée sur l'accueil simplifié.
enum Tache {
    case relance(Facture)
    case urssaf(PeriodeURSSAF, retard: Bool)
    case devisExpire(Devis)
    case aFacturer(Devis)
    case brouillonFacture(Facture)
    case brouillonDevis(Devis)
}

/// Chiffre d'affaires à comparer à un jeu de seuils. Une activité de services ou de vente seule n'a qu'un groupe ;
/// une activité mixte en a deux : le total face aux seuils des ventes, et la part des services face aux siens.
struct GroupeSeuils: Equatable, Identifiable {
    enum Portee: String {
        case ensemble, total, services

        /// À ajouter au nom du seuil, vide quand il n'y a pas d'ambiguïté.
        var suffixe: String {
            switch self {
            case .ensemble: ""
            case .total: " (ventes et services)"
            case .services: " (part des services)"
            }
        }
    }

    let portee: Portee
    let chiffreAffaires: Decimal
    let franchiseTVA: Decimal
    let majoreTVA: Decimal
    let plafondMicro: Decimal

    var id: Portee { portee }

    static func groupes(_ v: VentilationCA, parametres p: ParametresFiscaux, activite: CategorieActivite) -> [GroupeSeuils] {
        func services(_ portee: Portee, _ ca: Decimal) -> GroupeSeuils {
            GroupeSeuils(portee: portee, chiffreAffaires: ca, franchiseTVA: p.seuilFranchiseTVA,
                         majoreTVA: p.seuilMajoreTVA, plafondMicro: p.plafondMicro)
        }
        guard v.vente != 0 || (activite == .vente && v.services == 0) else { return [services(.ensemble, v.total)] }
        let mixte = v.services != 0
        let total = GroupeSeuils(portee: mixte ? .total : .ensemble, chiffreAffaires: v.total, franchiseTVA: p.seuilFranchiseTVAVente,
                                 majoreTVA: p.seuilMajoreTVAVente, plafondMicro: p.plafondMicroVente)
        return mixte ? [total, services(.services, v.services)] : [total]
    }
}

enum SeuilFiscal {
    case franchiseTVA, majoreTVA, plafondMicro
}

enum NiveauAlerteSeuil: Int {
    /// Au rythme actuel, le seuil sera franchi avant la fin de l'année.
    case rythme = 1
    /// Le chiffre d'affaires a atteint le pourcentage d'alerte.
    case approche = 2
    /// Le seuil est franchi.
    case depasse = 3

    var gravite: Int { rawValue }
}

/// Alerte affichée sur l'accueil quand le chiffre d'affaires approche ou dépasse un seuil.
struct AlerteSeuil: Equatable {
    let seuil: SeuilFiscal
    let niveau: NiveauAlerteSeuil
    let montantSeuil: Decimal
    let chiffreAffaires: Decimal
    let projection: Decimal?
    var portee: GroupeSeuils.Portee = .ensemble

    var reste: Decimal { max(0, montantSeuil - chiffreAffaires) }

    var pourcentage: Int {
        guard montantSeuil > 0 else { return 0 }
        return NSDecimalNumber(decimal: chiffreAffaires * 100 / montantSeuil).intValue
    }

    var titre: String { intitule + portee.suffixe }

    private var intitule: String {
        switch (seuil, niveau) {
        case (.majoreTVA, _): "Seuil majoré de TVA dépassé"
        case (.franchiseTVA, .depasse): "Franchise de TVA dépassée"
        case (.franchiseTVA, .approche): "Tu approches de la franchise de TVA"
        case (.franchiseTVA, .rythme): "Franchise de TVA à surveiller"
        case (.plafondMicro, .depasse): "Plafond micro-entreprise dépassé"
        case (.plafondMicro, .approche): "Tu approches du plafond micro-entreprise"
        case (.plafondMicro, .rythme): "Plafond micro-entreprise à surveiller"
        }
    }

    var explication: String {
        let seuilTexte = Montant.texte(montantSeuil)
        switch (seuil, niveau) {
        case (.majoreTVA, _):
            return "\(Montant.texte(chiffreAffaires)) encaissés pour un seuil de \(seuilTexte). La TVA est due dès la facture qui a fait dépasser ce seuil : ajoute-la à tes prochaines factures et demande un numéro de TVA intracommunautaire."
        case (.franchiseTVA, .depasse):
            return "\(Montant.texte(chiffreAffaires)) encaissés pour un seuil de \(seuilTexte). Tu restes sans TVA cette année tant que tu ne dépasses pas le seuil majoré, mais tu factureras la TVA à partir du 1er janvier prochain."
        case (.plafondMicro, .depasse):
            return "\(Montant.texte(chiffreAffaires)) encaissés pour un plafond de \(seuilTexte). Si tu le dépasses aussi l'an prochain, tu sortiras du régime micro au 1er janvier suivant."
        case (_, .approche):
            return "\(pourcentage) % atteints : plus que \(Montant.texte(reste)) avant \(seuilTexte)."
                + (projection.map { " Au rythme actuel, environ \(Montant.texte($0)) d'ici fin décembre." } ?? "")
        case (_, .rythme):
            return "\(pourcentage) % atteints, mais au rythme actuel tu arriverais à environ \(Montant.texte(projection ?? 0)) d'ici fin décembre, au-delà de \(seuilTexte)."
        }
    }
}

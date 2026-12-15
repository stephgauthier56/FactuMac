import Foundation

/// Chiffres du tableau de bord d'accueil, calculés à partir des données de la base.
struct TableauDeBord {
    let jour: Date
    let calendrier: Calendar
    let paiements: [Paiement]
    let factures: [Facture]
    let devis: [Devis]

    init(jour: Date = Date(), calendrier: Calendar = .current, paiements: [Paiement], factures: [Facture], devis: [Devis]) {
        self.jour = jour
        self.calendrier = calendrier
        self.paiements = paiements
        self.factures = factures
        self.devis = devis
    }

    var annee: Int { calendrier.component(.year, from: jour) }

    // MARK: Recettes

    /// Recettes encaissées (hors débours) entre deux dates, fin exclue.
    func recettes(du debut: Date, au fin: Date) -> Decimal {
        paiements.filter { $0.date >= debut && $0.date < fin }.reduce(0) { $0 + $1.recette }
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

    var aEncaisser: [Facture] {
        factures.filter { $0.estEmise && $0.type != .avoir && $0.resteDu > 0 }
            .sorted { $0.dateEcheance < $1.dateEcheance }
    }

    var enRetard: [Facture] { aEncaisser.filter { $0.statutReglement(au: jour) == .enRetard } }
    var totalDu: Decimal { aEncaisser.reduce(0) { $0 + $1.resteDu } }
    var totalRetard: Decimal { enRetard.reduce(0) { $0 + $1.resteDu } }

    // MARK: Devis

    /// Devis envoyés sans réponse : expirés d'abord, puis les plus anciens.
    var devisARelancer: [Devis] {
        devis.filter { $0.statut == .envoye }
            .sorted {
                let (a, b) = ($0.estExpire(au: jour), $1.estExpire(au: jour))
                if a != b { return a }
                return $0.dateEmission < $1.dateEmission
            }
    }

    /// Devis acceptés pour lesquels aucune facture de solde (ou facture complète) n'existe encore.
    var devisAFacturer: [Devis] {
        devis.filter { d in
            d.statut == .accepte && !d.factures.contains { $0.type == .solde || $0.type == .standard }
        }
        .sorted { ($0.dateAcceptation ?? $0.dateEmission) < ($1.dateAcceptation ?? $1.dateEmission) }
    }

    var montantDevisEnAttente: Decimal { devisARelancer.reduce(0) { $0 + $1.totaux.total } }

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

    func recettes(sur periode: PeriodeURSSAF) -> Decimal {
        CalculURSSAF.chiffreAffaires(paiements, periode: periode)
    }

    // MARK: Tâche du jour (mode débutant)

    /// Ce qui demande une action, du plus urgent au moins urgent.
    func taches(periodicite: PeriodiciteURSSAF, declarees: Set<String>, debutActivite: Date?) -> [Tache] {
        var t: [Tache] = enRetard.map { .relance($0) }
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

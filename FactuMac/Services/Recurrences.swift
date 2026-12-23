import Foundation
import SwiftData

/// Préparation des factures récurrentes.
enum Recurrences {
    /// Au-delà, on s'arrête : la suite sera préparée à l'ouverture suivante.
    static let maximumParPassage = 24

    /// Échéance suivante, au quantième voulu ou au dernier jour du mois s'il est plus court.
    static func dateSuivante(apres date: Date, periodicite: Periodicite, jourDuMois: Int, calendrier: Calendar = .current) -> Date {
        let debutMois = calendrier.dateInterval(of: .month, for: date)!.start
        let mois = calendrier.date(byAdding: .month, value: periodicite.mois, to: debutMois)!
        let dernier = calendrier.range(of: .day, in: .month, for: mois)!.count
        return calendrier.date(byAdding: .day, value: min(max(jourDuMois, 1), dernier) - 1, to: mois)!
    }

    /// Premier et dernier jour de la prestation facturée par le brouillon préparé à cette date.
    static func periode(_ periode: PeriodeFacturee, periodicite: Periodicite, jourDuMois: Int, le date: Date,
                        calendrier: Calendar = .current) -> (debut: Date, fin: Date) {
        let jour = calendrier.startOfDay(for: date)
        let debutMois = calendrier.dateInterval(of: .month, for: jour)!.start
        let debut: Date, finExclue: Date
        switch periode {
        case .moisEnCours:
            debut = debutMois
            finExclue = calendrier.date(byAdding: .month, value: periodicite.mois, to: debutMois)!
        case .moisEcoules:
            debut = calendrier.date(byAdding: .month, value: -periodicite.mois, to: debutMois)!
            finExclue = debutMois
        case .dateADate:
            debut = jour
            finExclue = dateSuivante(apres: jour, periodicite: periodicite, jourDuMois: jourDuMois, calendrier: calendrier)
        }
        return (debut, calendrier.date(byAdding: .day, value: -1, to: finExclue)!)
    }

    /// Ce qui empêche d'activer le modèle.
    static func problemes(_ r: FactureRecurrente) -> [String] {
        var p: [String] = []
        if r.client == nil { p.append("Aucun client n'est choisi.") }
        p += Validation.problemes(lignes: r.lignes)
        if r.estTerminee { p.append("La date de fin précède la prochaine facture.") }
        return p
    }

    /// Prépare les brouillons dont la date est arrivée, y compris ceux manqués pendant que l'app était fermée.
    /// Le brouillon et la nouvelle échéance sont enregistrés ensemble : un passage de plus ne crée pas de doublon.
    @MainActor
    @discardableResult
    static func preparer(contexte: ModelContext, jour: Date = Date(), calendrier: Calendar = .current) throws -> [Facture] {
        let aujourdHui = calendrier.startOfDay(for: jour)
        let actives = try contexte.fetch(FetchDescriptor<FactureRecurrente>(predicate: #Predicate { $0.active },
                                                                            sortBy: [SortDescriptor(\.prochaineDate)]))
        var preparees: [Facture] = []
        for r in actives {
            while calendrier.startOfDay(for: r.prochaineDate) <= aujourdHui, !r.estTerminee,
                  preparees.count < maximumParPassage {
                preparees.append(brouillon(r, contexte: contexte, calendrier: calendrier))
                r.prochaineDate = dateSuivante(apres: r.prochaineDate, periodicite: r.periodicite,
                                               jourDuMois: r.jourDuMois, calendrier: calendrier)
            }
        }
        if !preparees.isEmpty { try contexte.save() }
        return preparees
    }

    @MainActor
    private static func brouillon(_ r: FactureRecurrente, contexte: ModelContext, calendrier: Calendar) -> Facture {
        let f = Facture(client: r.client)
        contexte.insert(f)
        f.recurrence = r
        f.objet = r.objet
        f.delaiPaiementJours = r.delaiPaiementJours
        f.numeroBonCommande = r.numeroBonCommande
        f.adresseExecution = r.adresseExecution
        f.notes = r.notes
        f.proposerPaiementCarte = r.proposerPaiementCarte
        let p = periode(r.periode, periodicite: r.periodicite, jourDuMois: r.jourDuMois, le: r.prochaineDate, calendrier: calendrier)
        f.debutPrestation = p.debut
        f.finPrestation = p.fin
        for l in r.lignesOrdonnees { f.lignes.append(copieSansJustificatif(l)) }
        return f
    }

    /// Chaque échéance a sa propre facture fournisseur : son numéro et son achat ne se recopient pas,
    /// et un débours reste bloqué à l'émission tant qu'ils ne sont pas renseignés.
    private static func copieSansJustificatif(_ ligne: Ligne) -> Ligne {
        let l = ligne.copie()
        l.referenceFournisseur = ""
        l.justificatifAuNomDuClient = false
        l.achat = nil
        return l
    }

    /// Modèle vierge, inactif tant qu'il n'est pas complété.
    @MainActor
    static func nouvelle(contexte: ModelContext, jour: Date = Date(), calendrier: Calendar = .current) -> FactureRecurrente {
        let r = FactureRecurrente()
        contexte.insert(r)
        r.delaiPaiementJours = Entreprise.courante(contexte).delaiPaiementJours
        let debutMois = calendrier.dateInterval(of: .month, for: jour)!.start
        r.planifier(calendrier.date(byAdding: .month, value: 1, to: debutMois)!, calendrier: calendrier)
        r.ajouterLigne(.prestation)
        return r
    }

    /// Modèle tiré d'une facture existante, à relire puis activer. Première échéance : un mois après la facture.
    @MainActor
    static func depuis(_ facture: Facture, contexte: ModelContext, jour: Date = Date(), calendrier: Calendar = .current) -> FactureRecurrente {
        let r = FactureRecurrente(client: facture.client)
        contexte.insert(r)
        r.objet = facture.objet
        r.delaiPaiementJours = facture.delaiPaiementJours
        r.adresseExecution = facture.adresseExecution
        r.notes = facture.notes
        r.proposerPaiementCarte = facture.proposerPaiementCarte
        r.planifier(facture.estEmise ? facture.dateEmission : jour, calendrier: calendrier)
        avancer(r, apres: jour, calendrier: calendrier)
        for l in facture.lignesOrdonnees { r.lignes.append(copieSansJustificatif(l)) }
        return r
    }

    /// Remet en route un modèle suspendu : les échéances passées pendant la pause ne sont pas facturées.
    static func reprendre(_ r: FactureRecurrente, jour: Date = Date(), calendrier: Calendar = .current) {
        if calendrier.startOfDay(for: r.prochaineDate) < calendrier.startOfDay(for: jour) {
            let hier = calendrier.date(byAdding: .day, value: -1, to: jour)!
            avancer(r, apres: hier, calendrier: calendrier)
        }
        r.active = true
    }

    /// Avance l'échéance, au rythme du modèle, jusqu'à dépasser la date donnée.
    private static func avancer(_ r: FactureRecurrente, apres date: Date, calendrier: Calendar) {
        let limite = calendrier.startOfDay(for: date)
        while calendrier.startOfDay(for: r.prochaineDate) <= limite {
            r.prochaineDate = dateSuivante(apres: r.prochaineDate, periodicite: r.periodicite,
                                           jourDuMois: r.jourDuMois, calendrier: calendrier)
        }
    }
}

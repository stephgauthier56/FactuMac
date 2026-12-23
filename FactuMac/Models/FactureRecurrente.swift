import Foundation
import SwiftData

/// Rythme d'une facture récurrente.
enum Periodicite: String, Codable, CaseIterable, Identifiable {
    case mensuelle, bimestrielle, trimestrielle, semestrielle, annuelle

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .mensuelle: "Tous les mois"
        case .bimestrielle: "Tous les 2 mois"
        case .trimestrielle: "Tous les 3 mois"
        case .semestrielle: "Tous les 6 mois"
        case .annuelle: "Tous les ans"
        }
    }

    var mois: Int {
        switch self {
        case .mensuelle: 1
        case .bimestrielle: 2
        case .trimestrielle: 3
        case .semestrielle: 6
        case .annuelle: 12
        }
    }
}

/// Période de prestation inscrite sur chaque facture préparée.
enum PeriodeFacturee: String, Codable, CaseIterable, Identifiable {
    case moisEnCours, moisEcoules, dateADate

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .moisEnCours: "À partir du mois en cours"
        case .moisEcoules: "Mois écoulés"
        case .dateADate: "De date à date"
        }
    }
}

/// Modèle de facture préparée à intervalles réguliers (forfait mensuel, hébergement annuel…).
/// À chaque date prévue, FactuMac en tire une facture **brouillon** : rien n'est émis ni envoyé tout seul.
@Model
final class FactureRecurrente {
    var objet: String = ""
    var periodiciteRaw: String = Periodicite.mensuelle.rawValue
    var periodeRaw: String = PeriodeFacturee.moisEnCours.rawValue
    /// Jour où le prochain brouillon sera préparé.
    var prochaineDate: Date = Date()
    /// Quantième voulu : le 31 devient le 28 en février, puis revient au 31 en mars.
    var jourDuMois: Int = 1
    /// Dernier jour possible ; `nil` = sans fin.
    var dateFin: Date?
    /// Un nouveau modèle est inactif tant qu'il n'est pas complet et activé.
    var active: Bool = false

    var delaiPaiementJours: Int = 30
    var numeroBonCommande: String = ""
    var adresseExecution: String = ""
    var notes: String = ""
    var proposerPaiementCarte: Bool = true
    var dateCreation: Date = Date()

    var client: Client?
    @Relationship(deleteRule: .cascade, inverse: \Ligne.recurrence)
    var lignes: [Ligne] = []
    /// Factures déjà préparées ; elles restent si le modèle est supprimé.
    @Relationship(deleteRule: .nullify, inverse: \Facture.recurrence)
    var factures: [Facture] = []

    init(client: Client? = nil) {
        self.client = client
    }

    var periodicite: Periodicite {
        get { Periodicite(rawValue: periodiciteRaw) ?? .mensuelle }
        set { periodiciteRaw = newValue.rawValue }
    }

    var periode: PeriodeFacturee {
        get { PeriodeFacturee(rawValue: periodeRaw) ?? .moisEnCours }
        set { periodeRaw = newValue.rawValue }
    }

    var totaux: Totaux { Totaux(lignes: lignes) }

    /// La date de fin est passée : plus aucun brouillon ne sera préparé.
    var estTerminee: Bool {
        guard let dateFin else { return false }
        return Calendar.current.startOfDay(for: prochaineDate) > Calendar.current.startOfDay(for: dateFin)
    }

    /// Date choisie par l'utilisateur : son quantième devient celui des échéances suivantes.
    func planifier(_ date: Date, calendrier: Calendar = .current) {
        prochaineDate = calendrier.startOfDay(for: date)
        jourDuMois = calendrier.component(.day, from: date)
    }
}

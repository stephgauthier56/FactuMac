import Foundation
import SwiftData

enum StatutDevis: String, Codable, CaseIterable, Identifiable {
    case brouillon, envoye, accepte, refuse

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .brouillon: "Brouillon"
        case .envoye: "Envoyé"
        case .accepte: "Accepté"
        case .refuse: "Refusé"
        }
    }
}

@Model
final class Devis {
    /// Attribué à la finalisation (série D-AAAA-NNNN).
    var numero: String?
    var statutRaw: String = StatutDevis.brouillon.rawValue
    var dateCreation: Date = Date()
    var dateEmission: Date = Date()
    var validiteJours: Int = 30
    var objet: String = ""
    /// Délai ou date prévisionnelle d'exécution, en clair.
    var delaiExecution: String = ""
    /// Pourcentage d'acompte demandé à la signature (0 = aucun).
    var pourcentageAcompte: Decimal = 0
    var notes: String = ""
    var dateAcceptation: Date?

    var client: Client?
    @Relationship(deleteRule: .cascade, inverse: \Ligne.devis)
    var lignes: [Ligne] = []
    @Relationship(deleteRule: .nullify, inverse: \Facture.devis)
    var factures: [Facture] = []

    var emetteurFige: Data?
    var clientFige: Data?
    @Attribute(.externalStorage) var pdf: Data?

    init(client: Client? = nil) {
        self.client = client
    }

    var statut: StatutDevis {
        get { StatutDevis(rawValue: statutRaw) ?? .brouillon }
        set { statutRaw = newValue.rawValue }
    }

    var estModifiable: Bool { statut == .brouillon }

    var lignesTriees: [Ligne] { lignes.sorted { $0.ordre < $1.ordre } }

    var totaux: Totaux { Totaux(lignes: lignes) }

    var dateFinValidite: Date {
        Calendar.current.date(byAdding: .day, value: validiteJours, to: dateEmission) ?? dateEmission
    }

    /// Devis envoyé resté sans réponse au-delà de sa durée de validité.
    func estExpire(au jour: Date = Date()) -> Bool {
        statut == .envoye && Calendar.current.startOfDay(for: jour) > Calendar.current.startOfDay(for: dateFinValidite)
    }

    /// Acomptes déjà émis pour ce devis.
    var facturesAcompteEmises: [Facture] {
        factures.filter { $0.type == .acompte && $0.estEmise }
            .sorted { ($0.numero ?? "") < ($1.numero ?? "") }
    }

    var montantAcompteDemande: Decimal {
        Montant.arrondi(totaux.prestations * pourcentageAcompte / 100)
    }

    var nomClient: String {
        if let clientFige, let c = try? JSONDecoder().decode(Coordonnees.self, from: clientFige) { return c.nom }
        return client?.nomAffiche ?? "Sans client"
    }
}

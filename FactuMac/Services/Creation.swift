import Foundation
import SwiftData

/// Création d'un devis ou d'une facture vierge, avec les réglages par défaut de l'entreprise.
@MainActor
enum Creation {
    static func devis(pour client: Client? = nil, contexte: ModelContext) -> Devis {
        let entreprise = Entreprise.courante(contexte)
        let d = Devis(client: client)
        d.validiteJours = entreprise.validiteDevisJours
        d.pourcentageAcompte = Decimal(entreprise.pourcentageAcompteDefaut)
        contexte.insert(d)
        d.ajouterLigne(.prestation)
        return d
    }

    static func facture(pour client: Client? = nil, contexte: ModelContext) -> Facture {
        let f = Facture(client: client)
        f.delaiPaiementJours = Entreprise.courante(contexte).delaiPaiementJours
        contexte.insert(f)
        f.ajouterLigne(.prestation)
        return f
    }
}

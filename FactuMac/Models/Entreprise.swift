import Foundation
import SwiftData

/// Informations de la micro-entreprise, reprises sur les devis et les factures.
/// Une seule instance est attendue dans la base.
@Model
final class Entreprise {
    /// Prénom et nom de l'entrepreneur individuel.
    var nom: String = ""
    var nomCommercial: String = ""
    var siret: String = ""
    var codeAPE: String = ""

    var adresse: String = ""
    var complementAdresse: String = ""
    var codePostal: String = ""
    var ville: String = ""
    var email: String = ""
    var telephone: String = ""
    var siteWeb: String = ""

    var iban: String = ""
    var bic: String = ""

    /// Mention obligatoire en franchise en base de TVA.
    var mentionTVA: String = "TVA non applicable, art. 293 B du CGI"
    /// Délai de paiement par défaut (60 jours maximum entre professionnels).
    var delaiPaiementJours: Int = 30
    var mentionPenalites: String = "En cas de retard de paiement, des pénalités égales à trois fois le taux d'intérêt légal seront exigibles, ainsi qu'une indemnité forfaitaire pour frais de recouvrement de 40 €. Pas d'escompte pour paiement anticipé."

    init() {}

    /// Dénomination à faire figurer sur les documents : depuis 2022, le nom de
    /// l'entrepreneur individuel doit être suivi de « EI » ou « Entrepreneur individuel ».
    var denominationLegale: String {
        let base = nom.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty else { return "" }
        return base + " EI"
    }

    var siren: String { String(IdentifiantsEntreprise.chiffres(siret).prefix(9)) }
}

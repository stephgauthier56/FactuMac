import Foundation
import SwiftData

/// Préférence : mode débutant (parcours pas à pas, accueil simplifié). Activé par défaut.
enum Preferences {
    static let modeDebutant = "modeDebutant"

    /// Valeur hors des vues ; les vues la lisent avec `@AppStorage`.
    static var estDebutant: Bool { UserDefaults.standard.object(forKey: modeDebutant) as? Bool ?? true }
}

/// Document en cours de création dans le parcours pas à pas : une facture ou un devis brouillon.
@MainActor
enum DocumentAssistant {
    case facture(Facture)
    case devis(Devis)

    var estDevis: Bool { if case .devis = self { true } else { false } }

    /// « facture » ou « devis », pour les phrases.
    var nom: String { estDevis ? "devis" : "facture" }
    /// « ta facture » ou « ton devis ».
    var possessif: String { estDevis ? "ton devis" : "ta facture" }

    var client: Client? {
        get {
            switch self {
            case .facture(let f): f.client
            case .devis(let d): d.client
            }
        }
        nonmutating set {
            switch self {
            case .facture(let f): f.client = newValue
            case .devis(let d): d.client = newValue
            }
        }
    }

    var objet: String {
        get {
            switch self {
            case .facture(let f): f.objet
            case .devis(let d): d.objet
            }
        }
        nonmutating set {
            switch self {
            case .facture(let f): f.objet = newValue
            case .devis(let d): d.objet = newValue
            }
        }
    }

    var lignes: [Ligne] {
        switch self {
        case .facture(let f): f.lignesOrdonnees
        case .devis(let d): d.lignesOrdonnees
        }
    }

    @discardableResult
    func ajouter(_ type: TypeLigne) -> Ligne {
        switch self {
        case .facture(let f): f.ajouterLigne(type)
        case .devis(let d): d.ajouterLigne(type)
        }
    }

    func supprimer(_ ligne: Ligne, contexte: ModelContext) {
        switch self {
        case .facture(let f): f.supprimer(ligne, contexte: contexte)
        case .devis(let d): d.supprimer(ligne, contexte: contexte)
        }
    }

    var total: Decimal {
        switch self {
        case .facture(let f): f.totaux.netAPayer
        case .devis(let d): d.totaux.total
        }
    }

    var estTermine: Bool {
        switch self {
        case .facture(let f): f.estEmise
        case .devis(let d): d.statut != .brouillon
        }
    }

    var numero: String? {
        switch self {
        case .facture(let f): f.numero
        case .devis(let d): d.numero
        }
    }

    var pdf: Data? {
        switch self {
        case .facture(let f): f.pdf
        case .devis(let d): d.pdf
        }
    }

    func contenu(_ entreprise: Entreprise) -> ContenuDocument {
        switch self {
        case .facture(let f): ContenuDocument(facture: f, entreprise: entreprise)
        case .devis(let d): ContenuDocument(devis: d, entreprise: entreprise)
        }
    }

    func problemes(_ entreprise: Entreprise) -> [String] {
        switch self {
        case .facture(let f): Validation.problemes(facture: f, entreprise: entreprise)
        case .devis(let d): Validation.problemes(devis: d, entreprise: entreprise)
        }
    }

    /// Émet la facture (avec son lien de paiement par carte si Stripe est réglé) ou finalise le devis.
    func valider(_ entreprise: Entreprise, contexte: ModelContext, stripe: EtatStripe?, superpdp: EtatSuperPDP? = nil) async throws {
        switch self {
        case .facture(let f): try await EmissionFacture.emettre(f, entreprise: entreprise, contexte: contexte, stripe: stripe, superpdp: superpdp)
        case .devis(let d): try Emission.finaliser(d, entreprise: entreprise, contexte: contexte)
        }
    }

    func envoyerParCourriel(_ entreprise: Entreprise) throws {
        switch self {
        case .facture(let f): try EnvoiCourriel.envoyer(facture: f, entreprise: entreprise)
        case .devis(let d): try EnvoiCourriel.envoyer(devis: d, entreprise: entreprise)
        }
    }

    /// Première étape incomplète : 1 sans client, 2 sans prestation décrite, sinon 4 (on vérifie).
    var etapeDeReprise: Int {
        if client == nil { return 1 }
        return lignes.contains { !$0.designation.trimmingCharacters(in: .whitespaces).isEmpty } ? 4 : 2
    }

    /// Supprime les lignes laissées vides.
    func nettoyer(contexte: ModelContext) {
        for l in lignes where l.designation.trimmingCharacters(in: .whitespaces).isEmpty && l.prixUnitaire == 0 {
            supprimer(l, contexte: contexte)
        }
    }

    /// Brouillon resté vide (ni client ni ligne remplie) : supprimé quand on quitte.
    func supprimerSiVide(contexte: ModelContext) {
        guard !estTermine, client == nil,
              !lignes.contains(where: { !$0.designation.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
        switch self {
        case .facture(let f): contexte.delete(f)
        case .devis(let d): contexte.delete(d)
        }
    }
}

/// Parcours pas à pas ouvert dans la fenêtre.
struct Assistant: Identifiable {
    let id = UUID()
    let document: DocumentAssistant
    var etapeInitiale = 1
}

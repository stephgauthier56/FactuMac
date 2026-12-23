import Foundation
import SwiftData

/// Nature d'une ligne de devis ou de facture.
///
/// - `prestation` et `frais` entrent dans le chiffre d'affaires.
/// - `debours` (achat fait au nom et pour le compte du client, refacturé au centime)
///   est exclu du chiffre d'affaires, du livre de recettes et de l'URSSAF.
enum TypeLigne: String, Codable, CaseIterable, Identifiable {
    case prestation
    case frais
    case debours

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .prestation: "Prestation"
        case .frais: "Frais refacturés"
        case .debours: "Débours"
        }
    }

    /// Vrai si la ligne compte dans le chiffre d'affaires.
    var entreDansLeCA: Bool { self != .debours }
}

/// Ligne d'un devis ou d'une facture. Les montants sont hors taxes (franchise de TVA).
@Model
final class Ligne {
    var ordre: Int = 0
    /// Référence de l'article du catalogue d'où vient la ligne (copiée, pas liée).
    var referenceArticle: String = ""
    var typeRaw: String = TypeLigne.prestation.rawValue
    /// Catégorie d'activité (valeur brute de `CategorieActivite`) ; vide : l'activité principale, figée à l'émission.
    var categorieRaw: String = ""
    var designation: String = ""
    var quantite: Decimal = 1
    var unite: String = ""
    var prixUnitaire: Decimal = 0
    /// Remise en euros sur la ligne (rabais acquis).
    var remise: Decimal = 0

    // Débours uniquement
    var fournisseur: String = ""
    var referenceFournisseur: String = ""
    /// La facture du fournisseur est bien au nom du client.
    var justificatifAuNomDuClient: Bool = false
    var mandat: MandatDebours?
    /// Achat du registre que la ligne refacture (débours ou frais).
    var achat: Achat?

    var devis: Devis?
    var facture: Facture?
    /// Modèle de facture récurrente auquel la ligne appartient.
    var recurrence: FactureRecurrente?

    init(type: TypeLigne = .prestation, designation: String = "", quantite: Decimal = 1, prixUnitaire: Decimal = 0, ordre: Int = 0) {
        self.typeRaw = type.rawValue
        self.designation = designation
        self.quantite = quantite
        self.prixUnitaire = prixUnitaire
        self.ordre = ordre
    }

    var type: TypeLigne {
        get { TypeLigne(rawValue: typeRaw) ?? .prestation }
        set { typeRaw = newValue.rawValue }
    }

    var categorie: CategorieActivite? {
        get { CategorieActivite(rawValue: categorieRaw) }
        set { categorieRaw = newValue?.rawValue ?? "" }
    }

    var montant: Decimal { Montant.arrondi(quantite * prixUnitaire - remise) }

    /// Copie détachée, pour passer d'un devis à une facture ou d'une facture à un avoir.
    func copie() -> Ligne {
        let l = Ligne(type: type, designation: designation, quantite: quantite, prixUnitaire: prixUnitaire, ordre: ordre)
        l.referenceArticle = referenceArticle
        l.categorieRaw = categorieRaw
        l.unite = unite
        l.remise = remise
        l.fournisseur = fournisseur
        l.referenceFournisseur = referenceFournisseur
        l.justificatifAuNomDuClient = justificatifAuNomDuClient
        l.mandat = mandat
        l.achat = achat
        return l
    }
}

/// Mandat écrit par lequel le client autorise des achats en son nom (condition des débours).
@Model
final class MandatDebours {
    var nature: String = ""
    var plafond: Decimal = 0
    var dateSignature: Date = Date()
    var client: Client?
    @Relationship(deleteRule: .nullify, inverse: \Ligne.mandat)
    var lignes: [Ligne] = []

    init(client: Client? = nil, nature: String = "", plafond: Decimal = 0) {
        self.client = client
        self.nature = nature
        self.plafond = plafond
    }

    var libelle: String {
        "\(nature.isEmpty ? "Mandat" : nature) (plafond \(Montant.texte(plafond)))"
    }

    /// Débours déjà facturés sur des factures émises (hors avoirs).
    var montantConsomme: Decimal {
        lignes
            .filter { $0.facture?.estEmise == true && $0.facture?.type != .avoir }
            .reduce(0) { $0 + $1.montant }
    }
}

enum Montant {
    /// Arrondi commercial, au centime par défaut.
    static func arrondi(_ valeur: Decimal, decimales: Int = 2) -> Decimal {
        var entree = valeur
        var sortie = Decimal()
        NSDecimalRound(&sortie, &entree, decimales, .plain)
        return sortie
    }

    static let style = Decimal.FormatStyle.Currency(code: "EUR", locale: Locale(identifier: "fr_FR"))

    static func texte(_ valeur: Decimal) -> String { valeur.formatted(style) }
}

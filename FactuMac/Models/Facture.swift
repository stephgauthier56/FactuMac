import Foundation
import SwiftData

enum TypeFacture: String, Codable, CaseIterable, Identifiable {
    case standard, acompte, solde, avoir

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .standard: "Facture"
        case .acompte: "Facture d'acompte"
        case .solde: "Facture de solde"
        case .avoir: "Avoir"
        }
    }
}

/// Acompte repris sur une facture de solde, figé à l'émission.
struct AcompteDeduit: Codable, Hashable {
    var numero: String
    var date: Date
    var montant: Decimal
    /// Répartition par catégorie d'activité ; absente des soldes émis avant la v1.3.
    var ventilation: VentilationCA?
}

@Model
final class Facture {
    /// Attribué à l'émission (série F-AAAA-NNNN, commune aux factures, acomptes, soldes et avoirs).
    var numero: String?
    var typeRaw: String = TypeFacture.standard.rawValue
    var estEmise: Bool = false
    var dateCreation: Date = Date()
    /// Date d'émission : fixée au jour de l'émission.
    var dateEmission: Date = Date()
    var debutPrestation: Date = Date()
    var finPrestation: Date?
    var delaiPaiementJours: Int = 30
    var objet: String = ""
    var numeroBonCommande: String = ""
    /// Adresse d'exécution, si elle diffère de celle du client.
    var adresseExecution: String = ""
    var notes: String = ""
    /// Pour un avoir : numéro et date de la facture corrigée.
    var referenceOrigine: String = ""

    var client: Client?
    var devis: Devis?
    @Relationship(deleteRule: .cascade, inverse: \Ligne.facture)
    var lignes: [Ligne] = []
    @Relationship(deleteRule: .deny, inverse: \Paiement.facture)
    var paiements: [Paiement] = []
    /// Pour un avoir : la facture corrigée.
    var factureOrigine: Facture?
    @Relationship(deleteRule: .nullify, inverse: \Facture.factureOrigine)
    var avoirs: [Facture] = []
    /// Modèle récurrent qui a préparé cette facture.
    var recurrence: FactureRecurrente?

    var emetteurFige: Data?
    var clientFige: Data?
    var acomptesFiges: Data?
    @Attribute(.externalStorage) var pdf: Data?

    /// Paiement par carte en ligne (lien Stripe) proposé à l'émission, si une clé Stripe est enregistrée.
    var proposerPaiementCarte: Bool = true
    /// Lien de paiement Stripe : adresse donnée au client, identifiant (plink_…) et état.
    var lienPaiementURL: String = ""
    var lienPaiementID: String = ""
    /// Le lien accepte encore un paiement ; il est désactivé une fois la facture réglée ou annulée.
    var lienPaiementActif: Bool = false
    /// Lien créé avec une clé de test : aucun argent réel.
    var lienPaiementTest: Bool = false
    /// Montant demandé par le lien ; s'il ne correspond plus au reste dû (avoir, paiement partiel), le lien est désactivé.
    var lienPaiementMontant: Decimal = 0

    /// Transmission à la plateforme agréée (Super PDP) : état, identifiant chez la plateforme, dernier statut.
    var transmissionRaw: String = EtatTransmission.nonConcernee.rawValue
    var transmissionID: Int = 0
    /// Dernier statut du cycle de vie reçu (« fr:202 »…), et son libellé ou le motif d'un rejet.
    var transmissionStatut: String = ""
    var transmissionMessage: String = ""
    var transmissionDate: Date?
    /// Montant déjà déclaré encaissé à la plateforme (statut « Encaissée »).
    var encaissementDeclare: Decimal = 0

    /// Dates des relances faites (JSON), de la plus ancienne à la plus récente. Voir `relances`.
    var relancesEnregistrees: Data?

    init(type: TypeFacture = .standard, client: Client? = nil) {
        self.typeRaw = type.rawValue
        self.client = client
    }

    var transmission: EtatTransmission {
        get { EtatTransmission(rawValue: transmissionRaw) ?? .nonConcernee }
        set { transmissionRaw = newValue.rawValue }
    }

    var type: TypeFacture {
        get { TypeFacture(rawValue: typeRaw) ?? .standard }
        set { typeRaw = newValue.rawValue }
    }

    var dateEcheance: Date {
        Calendar.current.date(byAdding: .day, value: delaiPaiementJours, to: dateEmission) ?? dateEmission
    }

    /// Acomptes déduits : figés si la facture est émise, sinon ceux du devis à cet instant, diminués de leurs avoirs.
    var acomptesDeduits: [AcompteDeduit] {
        guard type == .solde else { return [] }
        if let acomptesFiges, let liste = try? JSONDecoder().decode([AcompteDeduit].self, from: acomptesFiges) {
            return liste
        }
        return (devis?.facturesAcompteEmises ?? []).map {
            AcompteDeduit(numero: $0.numero ?? "", date: $0.dateEmission, montant: $0.netApresAvoirs,
                          ventilation: $0.avoirs.filter(\.estEmise).reduce($0.ventilation) { $0 - $1.ventilation })
        }
    }

    var totaux: Totaux {
        Totaux(lignes: lignes, acomptes: acomptesDeduits.reduce(0) { $0 + $1.montant })
    }
}

/// Totaux d'un document. Tous les montants sont positifs ; un avoir est un montant à déduire.
struct Totaux: Equatable {
    /// Prestations et frais refacturés : chiffre d'affaires.
    var prestations: Decimal
    /// Débours : hors chiffre d'affaires.
    var debours: Decimal
    /// Acomptes déjà facturés (facture de solde).
    var acomptes: Decimal

    init(prestations: Decimal, debours: Decimal, acomptes: Decimal = 0) {
        self.prestations = prestations
        self.debours = debours
        self.acomptes = acomptes
    }

    init(lignes: [Ligne], acomptes: Decimal = 0) {
        self.init(
            prestations: lignes.filter { $0.type.entreDansLeCA }.reduce(0) { $0 + $1.montant },
            debours: lignes.filter { $0.type == .debours }.reduce(0) { $0 + $1.montant },
            acomptes: acomptes
        )
    }

    var total: Decimal { prestations + debours }
    var netAPayer: Decimal { total - acomptes }
}

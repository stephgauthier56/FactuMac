import Foundation
import SwiftData

/// Moyens de paiement acceptés : pas de chèque ni d'espèces.
enum ModePaiement: String, Codable, CaseIterable, Identifiable {
    case virement, carte, wero

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .virement: "Virement"
        case .carte: "Carte bancaire"
        case .wero: "Wero"
        }
    }
}

/// Encaissement (ou remboursement, montant négatif) rattaché à une facture.
/// Une fois enregistré il ne se modifie pas : une erreur se corrige par une écriture d'annulation.
@Model
final class Paiement {
    /// Jour où l'argent est reçu : c'est lui qui compte pour le livre de recettes et l'URSSAF.
    var date: Date = Date()
    var montant: Decimal = 0
    /// Part du montant correspondant à des débours, exclue du chiffre d'affaires. Figée à la saisie.
    var partDebours: Decimal = 0
    /// Parts de la recette en vente et en services BIC, figées à la saisie ; le reste est en BNC.
    var partVente: Decimal = 0
    var partServiceBIC: Decimal = 0
    var modeRaw: String = ModePaiement.virement.rawValue
    var reference: String = ""
    /// Opération du relevé bancaire d'où vient l'encaissement (voir `OperationBancaire.identifiant`) ; vide s'il est saisi à la main.
    var identifiantBancaire: String = ""
    var dateSaisie: Date = Date()
    /// Écriture qui annule un paiement saisi par erreur.
    var estAnnulation: Bool = false
    var libelleAnnulation: String = ""
    /// Ce paiement a fait l'objet d'une écriture d'annulation.
    var estAnnule: Bool = false

    var facture: Facture?

    init(facture: Facture?, date: Date, montant: Decimal, mode: ModePaiement, reference: String = "") {
        self.facture = facture
        self.date = date
        self.montant = montant
        self.modeRaw = mode.rawValue
        self.reference = reference
        if let facture {
            self.partDebours = Paiement.partDebours(montant: montant, facture: facture)
            self.ventilation = facture.ventilation.repartir(recette)
        }
    }

    var mode: ModePaiement {
        get { ModePaiement(rawValue: modeRaw) ?? .virement }
        set { modeRaw = newValue.rawValue }
    }

    /// Recette au sens du livre de recettes et de l'URSSAF (hors débours).
    var recette: Decimal { montant - partDebours }

    /// Recette par catégorie d'activité.
    var ventilation: VentilationCA {
        get { VentilationCA(vente: partVente, serviceBIC: partServiceBIC, liberal: recette - partVente - partServiceBIC) }
        set {
            partVente = newValue.vente
            partServiceBIC = newValue.serviceBIC
        }
    }

    /// Ventilation au prorata : la part de débours dans le montant à payer de la facture.
    static func partDebours(montant: Decimal, facture: Facture) -> Decimal {
        let t = facture.totaux
        guard t.debours != 0, t.netAPayer != 0 else { return 0 }
        let ratio = min(1, t.debours / t.netAPayer)
        return Montant.arrondi(montant * ratio)
    }

    var nature: String {
        if estAnnulation { return "Annulation" }
        guard let f = facture else { return "Encaissement" }
        if montant < 0 { return "Remboursement" }
        switch f.type {
        case .acompte: return "Acompte"
        case .solde: return "Solde"
        case .avoir: return "Remboursement"
        case .standard:
            if partVente == 0 { return "Prestation" }
            return partVente == recette ? "Vente" : "Vente et prestation"
        }
    }
}

/// Statut de règlement d'une facture émise.
enum StatutReglement: Equatable {
    case brouillon, aPayer, partielle, payee, enRetard, avoir

    var libelle: String {
        switch self {
        case .brouillon: "Brouillon"
        case .aPayer: "À payer"
        case .partielle: "Partiellement payée"
        case .payee: "Payée"
        case .enRetard: "En retard"
        case .avoir: "Avoir"
        }
    }
}

extension Facture {
    /// Montant encaissé (paiements moins annulations et remboursements).
    var montantEncaisse: Decimal { paiements.reduce(0) { $0 + $1.montant } }

    /// Avoirs émis qui réduisent cette facture.
    var montantAvoirs: Decimal {
        avoirs.filter(\.estEmise).reduce(0) { $0 + $1.totaux.netAPayer }
    }

    /// Ce que le client doit encore.
    var resteDu: Decimal {
        guard estEmise, type != .avoir else { return 0 }
        return max(0, netApresAvoirs - montantEncaisse)
    }

    /// Facture émise (hors avoir) dont il reste quelque chose à encaisser.
    var estAEncaisser: Bool { estEmise && type != .avoir && resteDu > 0 }

    /// Avoir émis : ce qui n'a pas encore été remboursé au client.
    var resteARembourser: Decimal {
        guard estEmise, type == .avoir else { return 0 }
        return max(0, totaux.netAPayer + montantEncaisse)
    }

    /// Ce qui reste facturé une fois les avoirs émis déduits.
    var netApresAvoirs: Decimal { totaux.netAPayer - montantAvoirs }

    /// Factures à encaisser, de l'échéance la plus proche à la plus lointaine.
    static func aEncaisser(_ factures: [Facture]) -> [Facture] {
        factures.filter(\.estAEncaisser).sorted { $0.dateEcheance < $1.dateEcheance }
    }

    func statutReglement(au jour: Date = Date()) -> StatutReglement {
        if !estEmise { return .brouillon }
        if type == .avoir { return .avoir }
        if resteDu == 0 { return .payee }
        if Calendar.current.startOfDay(for: jour) > Calendar.current.startOfDay(for: dateEcheance) { return .enRetard }
        return montantEncaisse > 0 ? .partielle : .aPayer
    }
}

/// Enregistrement des encaissements.
enum Encaissement {
    enum Erreur: LocalizedError {
        case montantInvalide, factureNonEmise, depasse(Decimal), depasseAvoir(Decimal)
        var errorDescription: String? {
            switch self {
            case .montantInvalide: "Le montant doit être positif."
            case .factureNonEmise: "Seule une facture émise peut recevoir un paiement."
            case .depasse(let reste): "Le montant dépasse le reste dû (\(Montant.texte(reste)))."
            case .depasseAvoir(let reste): "Le montant dépasse ce qui reste à rembourser (\(Montant.texte(reste)))."
            }
        }
    }

    @discardableResult
    static func enregistrer(_ montant: Decimal, sur facture: Facture, le date: Date, mode: ModePaiement,
                            reference: String = "", identifiantBancaire: String = "", contexte: ModelContext) throws -> Paiement {
        guard facture.estEmise else { throw Erreur.factureNonEmise }
        guard montant > 0 else { throw Erreur.montantInvalide }
        let p: Paiement
        if facture.type == .avoir {
            // Remboursement au client : recette négative.
            guard montant <= facture.resteARembourser else { throw Erreur.depasseAvoir(facture.resteARembourser) }
            p = Paiement(facture: facture, date: date, montant: -montant, mode: mode, reference: reference)
        } else {
            guard montant <= facture.resteDu else { throw Erreur.depasse(facture.resteDu) }
            p = Paiement(facture: facture, date: date, montant: montant, mode: mode, reference: reference)
        }
        p.identifiantBancaire = identifiantBancaire
        contexte.insert(p)
        try contexte.save()
        return p
    }

    /// Contre-passation : une écriture de même montant, de signe opposé, datée du jour.
    @discardableResult
    static func annuler(_ paiement: Paiement, le date: Date = Date(), contexte: ModelContext) throws -> Paiement {
        precondition(!paiement.estAnnule && !paiement.estAnnulation)
        paiement.estAnnule = true
        let a = Paiement(facture: paiement.facture, date: date, montant: -paiement.montant, mode: paiement.mode,
                         reference: paiement.reference)
        a.partDebours = -paiement.partDebours
        a.ventilation = -paiement.ventilation
        a.estAnnulation = true
        a.libelleAnnulation = "Annule l'encaissement du \(ContenuDocument.date(paiement.date))"
        contexte.insert(a)
        try contexte.save()
        return a
    }
}

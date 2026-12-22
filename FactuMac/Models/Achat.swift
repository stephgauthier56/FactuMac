import Foundation
import SwiftData

/// À quoi sert un achat : c'est ce qui décide s'il doit être refacturé, et comment.
enum DestinationAchat: String, Codable, CaseIterable, Identifiable {
    /// Acheté au nom et pour le compte du client, refacturé au centime, hors chiffre d'affaires.
    case debours
    /// Acheté à mon nom puis refacturé : la refacturation entre dans le chiffre d'affaires.
    case frais
    /// Pour l'activité, non refacturé (en micro-entreprise, il n'est pas déductible).
    case interne

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .debours: "Débours (au nom du client)"
        case .frais: "Refacturé (dans le CA)"
        case .interne: "Pour mon activité"
        }
    }

    var libelleCourt: String {
        switch self {
        case .debours: "Débours"
        case .frais: "Refacturé"
        case .interne: "Interne"
        }
    }

    /// Type de ligne de facture qui reprend cet achat.
    var typeLigne: TypeLigne? {
        switch self {
        case .debours: .debours
        case .frais: .frais
        case .interne: nil
        }
    }
}

enum CategorieAchat: String, Codable, CaseIterable, Identifiable {
    case hebergement, nomDeDomaine, licence, logiciel, materiel, marchandises, sousTraitance, autre

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .hebergement: "Hébergement"
        case .nomDeDomaine: "Nom de domaine"
        case .licence: "Licence, extension, thème"
        case .logiciel: "Abonnement logiciel"
        case .materiel: "Matériel"
        case .marchandises: "Marchandises à revendre"
        case .sousTraitance: "Sous-traitance"
        case .autre: "Autre"
        }
    }
}

enum ReglementAchat: String, Codable, CaseIterable, Identifiable {
    case carte, virement, prelevement, paypal, autre

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .carte: "Carte bancaire"
        case .virement: "Virement"
        case .prelevement: "Prélèvement"
        case .paypal: "PayPal"
        case .autre: "Autre"
        }
    }
}

/// Où en est la refacturation d'un achat.
enum EtatRefacturation: Equatable {
    /// Achat pour l'activité : rien à refacturer.
    case sansObjet
    case aRefacturer
    /// Repris sur une facture encore en brouillon.
    case enCours
    case refacture

    var libelle: String {
        switch self {
        case .sansObjet: "—"
        case .aRefacturer: "À refacturer"
        case .enCours: "Sur un brouillon"
        case .refacture: "Refacturé"
        }
    }
}

/// Une dépense de l'entreprise, avec sa pièce justificative.
@Model
final class Achat {
    var date: Date = Date()
    var fournisseur: String = ""
    var designation: String = ""
    /// Numéro de la facture du fournisseur.
    var numeroFacture: String = ""
    var categorieRaw: String = CategorieAchat.autre.rawValue
    var destinationRaw: String = DestinationAchat.interne.rawValue
    var reglementRaw: String = ReglementAchat.carte.rawValue
    /// Montant réellement payé, TVA comprise (en franchise, la TVA n'est pas récupérable).
    var montant: Decimal = 0
    /// Dont TVA, pour information.
    var tva: Decimal = 0
    /// La facture du fournisseur est établie au nom du client (condition d'un débours).
    var auNomDuClient: Bool = false
    var notes: String = ""

    /// Client pour qui l'achat a été fait (débours ou frais refacturés).
    var client: Client?

    /// Pièce justificative (PDF ou image), gardée dans la base, hors du fichier principal.
    @Attribute(.externalStorage) var justificatif: Data?
    var nomJustificatif: String = ""

    /// Lignes de factures qui refacturent cet achat.
    @Relationship(deleteRule: .nullify, inverse: \Ligne.achat)
    var lignes: [Ligne] = []

    var dateSaisie: Date = Date()

    /// Facture électronique reçue par la plateforme agréée (identifiant Super PDP), 0 sinon.
    var superpdpID: Int = 0
    /// Ajouté automatiquement : catégorie et destination restent à vérifier.
    var aVerifier: Bool = false

    init(date: Date = Date(), fournisseur: String = "", designation: String = "", montant: Decimal = 0,
         destination: DestinationAchat = .interne, categorie: CategorieAchat = .autre, client: Client? = nil) {
        self.date = date
        self.fournisseur = fournisseur
        self.designation = designation
        self.montant = montant
        self.destinationRaw = destination.rawValue
        self.categorieRaw = categorie.rawValue
        self.client = client
    }

    var destination: DestinationAchat {
        get { DestinationAchat(rawValue: destinationRaw) ?? .interne }
        set { destinationRaw = newValue.rawValue }
    }

    var categorie: CategorieAchat {
        get { CategorieAchat(rawValue: categorieRaw) ?? .autre }
        set { categorieRaw = newValue.rawValue }
    }

    var reglement: ReglementAchat {
        get { ReglementAchat(rawValue: reglementRaw) ?? .carte }
        set { reglementRaw = newValue.rawValue }
    }

    var aUnJustificatif: Bool { justificatif != nil }

    /// Lignes de factures (hors avoirs) qui reprennent l'achat.
    private var lignesFacturees: [Ligne] {
        lignes.filter { $0.type != .prestation && $0.facture != nil && $0.facture?.type != .avoir }
    }

    /// Factures émises qui refacturent l'achat.
    var facturesEmises: [Facture] {
        lignesFacturees.compactMap(\.facture).filter(\.estEmise)
    }

    var etatRefacturation: EtatRefacturation {
        guard destination != .interne else { return .sansObjet }
        let lignes = lignesFacturees
        if lignes.contains(where: { $0.facture?.estEmise == true }) { return .refacture }
        return lignes.isEmpty ? .aRefacturer : .enCours
    }

    /// Ce qui manque pour qu'un débours soit valable (facture au nom du client, client, pièce).
    var alertes: [String] {
        var a: [String] = []
        if aVerifier { a.append("Reçu par Super PDP : catégorie et destination à vérifier") }
        if !aUnJustificatif { a.append("Pas de justificatif") }
        if destination != .interne && client == nil { a.append("Client à préciser") }
        if destination == .debours && !auNomDuClient { a.append("Facture pas au nom du client : ce n'est pas un débours") }
        return a
    }

    func correspond(a texte: String) -> Bool {
        [fournisseur, designation, numeroFacture, notes, client?.nomAffiche ?? "", categorie.libelle]
            .contains { $0.localizedCaseInsensitiveContains(texte) }
    }
}

extension Ligne {
    /// Reprend un achat sur la ligne : fournisseur, numéro de sa facture, montant exact.
    func reprendre(_ achat: Achat) {
        if let t = achat.destination.typeLigne { type = t }
        self.achat = achat
        if designation.trimmingCharacters(in: .whitespaces).isEmpty { designation = achat.designation }
        quantite = 1
        remise = 0
        prixUnitaire = achat.montant
        fournisseur = achat.fournisseur
        referenceFournisseur = achat.numeroFacture
        justificatifAuNomDuClient = achat.auNomDuClient
    }
}

/// Calculs du registre des achats.
enum RegistreAchats {
    struct Totaux: Equatable {
        var total: Decimal = 0
        var debours: Decimal = 0
        var frais: Decimal = 0
        var interne: Decimal = 0
        /// Débours et frais pas encore repris sur une facture émise.
        var aRefacturer: Decimal = 0
        var sansJustificatif = 0
    }

    static func totaux(_ achats: [Achat]) -> Totaux {
        var t = Totaux()
        for a in achats {
            t.total += a.montant
            switch a.destination {
            case .debours: t.debours += a.montant
            case .frais: t.frais += a.montant
            case .interne: t.interne += a.montant
            }
            if a.etatRefacturation == .aRefacturer || a.etatRefacturation == .enCours { t.aRefacturer += a.montant }
            if !a.aUnJustificatif { t.sansJustificatif += 1 }
        }
        return t
    }

    /// Achats qu'on peut reprendre sur une ligne : même client (ou sans client), pas encore refacturés,
    /// de la bonne nature. L'achat déjà lié à la ligne reste proposé.
    static func aReprendre(pour ligne: Ligne, client: Client?, parmi achats: [Achat]) -> [Achat] {
        achats
            .filter { a in
                if a === ligne.achat { return true }
                guard a.destination.typeLigne == ligne.type else { return false }
                guard a.client == nil || client == nil || a.client === client else { return false }
                return a.etatRefacturation == .aRefacturer
            }
            .sorted { $0.date > $1.date }
    }

    /// Crée une facture brouillon pour le client avec une ligne par achat.
    @MainActor
    static func refacturer(_ achats: [Achat], contexte: ModelContext) -> Facture? {
        let aFacturer = achats.filter { $0.destination != .interne }.sorted { $0.date < $1.date }
        guard let premier = aFacturer.first else { return nil }
        let f = Creation.facture(pour: premier.client, contexte: contexte)
        f.objet = aFacturer.count == 1 ? premier.designation : "Refacturation d'achats"
        // La ligne vide préparée par défaut sert pour le premier achat.
        for (i, a) in aFacturer.enumerated() {
            let ligne = i == 0 ? (f.lignesOrdonnees.first ?? f.ajouterLigne(.prestation)) : f.ajouterLigne(.prestation)
            ligne.designation = ""
            ligne.reprendre(a)
        }
        return f
    }

    /// Nom de fichier sûr pour ouvrir ou exporter un justificatif.
    static func nomFichier(_ achat: Achat) -> String {
        if !achat.nomJustificatif.isEmpty { return achat.nomJustificatif }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let base = "\(f.string(from: achat.date)) \(achat.fournisseur.isEmpty ? "achat" : achat.fournisseur)"
        return base.replacingOccurrences(of: "/", with: "-") + ".pdf"
    }
}

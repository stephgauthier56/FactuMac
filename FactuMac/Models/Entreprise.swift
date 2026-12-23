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
    /// Activité principale (valeur brute de `CategorieActivite`).
    var activiteRaw: String = CategorieActivite.liberal.rawValue
    /// Exerce aussi une activité d'une autre catégorie : elle se choisit alors ligne par ligne.
    var activiteMixte: Bool = false
    /// Artisan (et non commerçant) : change la contribution formation et la taxe de chambre du BIC.
    var estArtisan: Bool = false
    /// Mon adresse de facturation électronique (annuaire), sans « 0225: ». Vide : le SIREN.
    var adresseFacturation: String = ""

    var adresse: String = ""
    var complementAdresse: String = ""
    var codePostal: String = ""
    var ville: String = ""
    var email: String = ""
    var telephone: String = ""
    var siteWeb: String = ""

    /// Périodicité de la déclaration de chiffre d'affaires à l'URSSAF.
    /// Stockée en texte (valeur brute de `PeriodiciteURSSAF`).
    var periodiciteURSSAFBrute: String = PeriodiciteURSSAF.mensuelle.rawValue

    /// Option pour le versement libératoire de l'impôt sur le revenu.
    var versementLiberatoire: Bool = false
    /// Début d'activité : sert au prorata des seuils l'année de création.
    var dateDebutActivite: Date?

    var iban: String = ""
    var bic: String = ""

    /// Mention obligatoire en franchise en base de TVA, telle que saisie. Sur les documents, passer par
    /// `mentionTVA(le:)`, qui choisit l'article en vigueur à leur date.
    var mentionTVA: String = MentionTVA.cgi
    /// Délai de paiement par défaut (60 jours maximum entre professionnels).
    var delaiPaiementJours: Int = 30
    /// Taux des pénalités de retard. L'indemnité de 40 € (clients professionnels)
    /// et l'escompte « néant » sont ajoutés automatiquement sur les factures.
    var mentionPenalites: String = "Pénalités de retard : trois fois le taux d'intérêt légal en vigueur."

    /// Relances : jours après l'échéance pour la première, puis entre deux relances.
    var premiereRelanceJours: Int = 1
    var intervalleRelanceJours: Int = 14

    /// Durée de validité des devis, en jours.
    var validiteDevisJours: Int = 30
    /// Acompte proposé par défaut sur les nouveaux devis, en pourcentage.
    var pourcentageAcompteDefaut: Int = 30

    /// Couleur des titres et des filets sur les documents (« #RRGGBB ») ; vide = noir et gris.
    var couleurDocuments: String = ""
    /// Logo imprimé en haut des documents : PNG sRGB opaque, 1000 × 500 pixels au plus
    /// (voir `LogoEntreprise.preparer`) ; `nil` = pas de logo.
    @Attribute(.externalStorage) var logo: Data?

    init() {}

    /// Dénomination à faire figurer sur les documents : depuis 2022, le nom de
    /// l'entrepreneur individuel doit être suivi de « EI » ou « Entrepreneur individuel ».
    var denominationLegale: String {
        let base = nom.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty else { return "" }
        return base + " EI"
    }

    var periodiciteURSSAF: PeriodiciteURSSAF {
        get { PeriodiciteURSSAF(rawValue: periodiciteURSSAFBrute) ?? .mensuelle }
        set { periodiciteURSSAFBrute = newValue.rawValue }
    }

    var activite: CategorieActivite {
        get { CategorieActivite(rawValue: activiteRaw) ?? .liberal }
        set { activiteRaw = newValue.rawValue }
    }

    /// Vrai si une partie de l'activité peut relever du BIC.
    var peutEtreBIC: Bool { activite != .liberal || activiteMixte }

    var siren: String { String(IdentifiantsEntreprise.chiffres(siret).prefix(9)) }
}

/// Rythme de déclaration du chiffre d'affaires à l'URSSAF.
enum PeriodiciteURSSAF: String, CaseIterable, Identifiable {
    case mensuelle
    case trimestrielle

    var id: String { rawValue }
    var libelle: String {
        switch self {
        case .mensuelle: "Mensuelle"
        case .trimestrielle: "Trimestrielle"
        }
    }
}

/// Mention de la franchise en base : la TVA quitte le CGI pour le CIBS le 1er janvier 2027
/// (ordonnance n° 2025-1247). L'ancienne référence reste admise jusqu'au 30 juin 2028 (BOI-RES-TVA-000253).
enum MentionTVA {
    static let cgi = "TVA non applicable, art. 293 B du CGI"
    static let cibs = "TVA non applicable, art. L. 233-3 du CIBS"

    static func enVigueur(le date: Date) -> String {
        Calendar.current.component(.year, from: date) >= 2027 ? cibs : cgi
    }

    /// Vrai pour une mention vide ou l'une des deux mentions légales, à la ponctuation près :
    /// elle suit alors la loi. Tout autre texte a été choisi par l'utilisateur.
    static func estStandard(_ mention: String) -> Bool {
        let m = reduite(mention)
        return m.isEmpty || m == reduite(cgi) || m == reduite(cibs)
    }

    private static func reduite(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "article", with: "art").filter { $0.isLetter || $0.isNumber }
    }
}

extension Entreprise {
    /// Mention de TVA à imprimer sur un document de cette date. Un texte personnalisé est gardé tel quel.
    func mentionTVA(le date: Date) -> String {
        MentionTVA.estStandard(mentionTVA) ? MentionTVA.enVigueur(le: date) : mentionTVA
    }

    /// L'unique fiche entreprise, créée si besoin.
    static func courante(_ contexte: ModelContext) -> Entreprise {
        if let e = try? contexte.fetch(FetchDescriptor<Entreprise>()).first { return e }
        let e = Entreprise()
        contexte.insert(e)
        return e
    }
}

extension Entreprise {
    /// « Bonjour Camille », ou « Bonsoir Camille » à partir de 18 h.
    func salutation(le date: Date = Date(), calendrier: Calendar = .current) -> String {
        let debut = calendrier.component(.hour, from: date) >= 18 ? "Bonsoir" : "Bonjour"
        guard let prenom = nom.split(separator: " ").first else { return debut }
        return "\(debut) \(prenom)"
    }
}

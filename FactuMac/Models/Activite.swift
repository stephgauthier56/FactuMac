import Foundation

/// Catégorie d'activité d'une recette : elle décide du taux de cotisations, du seuil applicable
/// et de la case de la déclaration de revenus.
enum CategorieActivite: String, Codable, CaseIterable, Identifiable {
    /// Achat-revente, fabrication pour la vente, vente à consommer sur place (BIC).
    case vente = "bic-vente"
    /// Prestations de services commerciales ou artisanales (BIC).
    case serviceBIC = "bic-service"
    /// Prestations libérales non réglementées (BNC).
    case liberal = "bnc"

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .vente: "Vente de marchandises (BIC)"
        case .serviceBIC: "Prestations commerciales ou artisanales (BIC)"
        case .liberal: "Prestations libérales (BNC)"
        }
    }

    var libelleCourt: String {
        switch self {
        case .vente: "Ventes"
        case .serviceBIC: "Services BIC"
        case .liberal: "Libéral BNC"
        }
    }

    /// Case de la 2042-C-PRO (déclarant 1), sans puis avec versement libératoire.
    func caseImpot(versementLiberatoire: Bool) -> String {
        switch (self, versementLiberatoire) {
        case (.vente, false): "case 5KO (micro-BIC, ventes)"
        case (.vente, true): "case 5TA (micro-BIC, ventes, avec versement libératoire)"
        case (.serviceBIC, false): "case 5KP (micro-BIC, prestations de services)"
        case (.serviceBIC, true): "case 5TB (micro-BIC, prestations de services, avec versement libératoire)"
        case (.liberal, false): "case 5HQ (micro-BNC)"
        case (.liberal, true): "case 5TE (micro-BNC avec versement libératoire)"
        }
    }
}

/// Chiffre d'affaires réparti par catégorie d'activité.
struct VentilationCA: Codable, Hashable {
    var vente: Decimal = 0
    var serviceBIC: Decimal = 0
    var liberal: Decimal = 0

    subscript(categorie: CategorieActivite) -> Decimal {
        get {
            switch categorie {
            case .vente: vente
            case .serviceBIC: serviceBIC
            case .liberal: liberal
            }
        }
        set {
            switch categorie {
            case .vente: vente = newValue
            case .serviceBIC: serviceBIC = newValue
            case .liberal: liberal = newValue
            }
        }
    }

    var total: Decimal { vente + serviceBIC + liberal }
    /// Prestations de services, BIC et BNC confondues (les seuils ne les distinguent pas).
    var services: Decimal { serviceBIC + liberal }
    /// Catégories qui ont un montant, dans l'ordre des déclarations.
    var categories: [CategorieActivite] { CategorieActivite.allCases.filter { self[$0] != 0 } }
    /// Vrai s'il y a autre chose que du libéral.
    var comporteBIC: Bool { vente != 0 || serviceBIC != 0 }

    static func + (a: Self, b: Self) -> Self {
        Self(vente: a.vente + b.vente, serviceBIC: a.serviceBIC + b.serviceBIC, liberal: a.liberal + b.liberal)
    }

    static func - (a: Self, b: Self) -> Self {
        Self(vente: a.vente - b.vente, serviceBIC: a.serviceBIC - b.serviceBIC, liberal: a.liberal - b.liberal)
    }

    static prefix func - (a: Self) -> Self { Self() - a }

    /// Répartit un montant au prorata de cette ventilation. Les parts sont arrondies au centime et la
    /// catégorie la plus importante absorbe l'arrondi : leur somme est toujours exactement le montant.
    func repartir(_ montant: Decimal) -> VentilationCA {
        let poids = CategorieActivite.allCases.map { (categorie: $0, valeur: max(0, self[$0])) }.filter { $0.valeur > 0 }
        guard let principale = poids.max(by: { $0.valeur < $1.valeur }) else { return VentilationCA(liberal: montant) }
        let somme = poids.reduce(Decimal(0)) { $0 + $1.valeur }
        var resultat = VentilationCA()
        for p in poids where p.categorie != principale.categorie {
            resultat[p.categorie] = Montant.arrondi(montant * p.valeur / somme)
        }
        resultat[principale.categorie] = montant - resultat.total
        return resultat
    }
}

/// Nature des opérations d'un document : mention obligatoire et cadre de facturation Factur-X.
enum NatureOperations {
    case services, biens, mixte

    var mention: String {
        switch self {
        case .services: "Nature des opérations : prestations de services."
        case .biens: "Nature des opérations : livraisons de biens."
        case .mixte: "Nature des opérations : livraisons de biens et prestations de services."
        }
    }

    /// Cadre de facturation (BT-23) : B1 biens, S1 services, M1 facture mixte.
    var cadreFacturation: String {
        switch self {
        case .services: "S1"
        case .biens: "B1"
        case .mixte: "M1"
        }
    }
}

extension TypeLigne {
    /// Libellé adapté à l'activité : une ligne ordinaire est une vente chez un commerçant.
    func libelle(pour categorie: CategorieActivite) -> String {
        self == .prestation && categorie == .vente ? "Vente" : libelle
    }
}

extension AvecLignes {
    /// Chiffre d'affaires des lignes par catégorie ; `defaut` pour les lignes sans catégorie propre.
    func ventilationLignes(defaut: CategorieActivite) -> VentilationCA {
        var v = VentilationCA()
        for l in lignes where l.type.entreDansLeCA { v[l.categorie ?? defaut] += l.montant }
        return v
    }

    func nature(defaut: CategorieActivite) -> NatureOperations {
        let categories = Set(lignes.filter { $0.type.entreDansLeCA }.map { $0.categorie ?? defaut })
        if !categories.contains(.vente) { return .services }
        return categories.count == 1 ? .biens : .mixte
    }

    /// À l'émission, écrit la catégorie de chaque ligne : changer d'activité ensuite ne modifie pas le passé.
    func figerCategories(_ defaut: CategorieActivite) {
        for l in lignes where l.type.entreDansLeCA && l.categorie == nil { l.categorie = defaut }
    }
}

extension Facture {
    /// Catégorie des lignes qui n'en portent pas : avant la 1.3, tout ce qui a été émis était en BNC.
    func categorieParDefaut(_ entreprise: Entreprise) -> CategorieActivite { estEmise ? .liberal : entreprise.activite }

    /// Chiffre d'affaires de la facture par catégorie, acomptes déjà facturés déduits.
    var ventilation: VentilationCA {
        let lignes = ventilationLignes(defaut: .liberal)
        return acomptesDeduits.reduce(lignes) { $0 - ($1.ventilation ?? lignes.repartir($1.montant)) }
    }
}

extension Devis {
    func categorieParDefaut(_ entreprise: Entreprise) -> CategorieActivite { numero != nil ? .liberal : entreprise.activite }
}

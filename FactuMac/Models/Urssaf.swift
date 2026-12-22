import Foundation
import SwiftData

/// Taux et seuils d'une année. Ils changent par loi de finances : jamais codés en dur dans les calculs.
@Model
final class ParametresFiscaux {
    @Attribute(.unique) var annee: Int = 2026
    /// Cotisations sociales, libéral non réglementé BNC (en %).
    var tauxCotisations: Decimal = Decimal(string: "25.6")!
    /// Contribution à la formation professionnelle (en %).
    var tauxCFP: Decimal = Decimal(string: "0.2")!
    /// Versement libératoire de l'impôt sur le revenu, BNC (en %).
    var tauxVersementLiberatoire: Decimal = Decimal(string: "2.2")!
    /// Prestations de services (BIC et BNC).
    var seuilFranchiseTVA: Decimal = 37_500
    var seuilMajoreTVA: Decimal = 41_250
    var plafondMicro: Decimal = 83_600
    var seuilCompteDedie: Decimal = 10_000

    // Vente de marchandises (BIC). En activité mixte, ces seuils s'appliquent au total ventes + services.
    var tauxCotisationsVente: Decimal = Decimal(string: "12.3")!
    var tauxVersementLiberatoireVente: Decimal = 1
    var tauxCFPVente: Decimal = Decimal(string: "0.1")!
    var seuilFranchiseTVAVente: Decimal = 85_000
    var seuilMajoreTVAVente: Decimal = 93_500
    var plafondMicroVente: Decimal = 203_100

    // Prestations de services commerciales ou artisanales (BIC).
    var tauxCotisationsServiceBIC: Decimal = Decimal(string: "21.2")!
    var tauxVersementLiberatoireServiceBIC: Decimal = Decimal(string: "1.7")!
    var tauxCFPServiceBIC: Decimal = Decimal(string: "0.2")!

    /// Formation professionnelle des artisans, ventes et services.
    var tauxCFPArtisan: Decimal = Decimal(string: "0.3")!
    // Taxe pour frais de chambre : CCI (commerçants) ou CMA (artisans, hors Alsace et Moselle).
    var tauxChambreVente: Decimal = Decimal(string: "0.015")!
    var tauxChambreServiceBIC: Decimal = Decimal(string: "0.044")!
    var tauxChambreVenteArtisan: Decimal = Decimal(string: "0.22")!
    var tauxChambreServiceArtisan: Decimal = Decimal(string: "0.48")!

    /// Part d'un seuil (en %) à partir de laquelle l'accueil prévient qu'il approche.
    var pourcentageAlerteSeuil: Decimal = 80
    /// Faux tant que les valeurs n'ont pas été vérifiées pour cette année.
    var verifie: Bool = true
    /// Version du fichier de taux publié d'où viennent ces valeurs ; vide si elles ont été saisies ou reprises.
    var versionTaux: String = ""

    init(annee: Int) {
        self.annee = annee
    }

    /// Taux et seuils fixés par la loi, sous le nom qu'ils portent dans le fichier de taux publié.
    static let valeursLegales: [(nom: String, chemin: ReferenceWritableKeyPath<ParametresFiscaux, Decimal>)] = [
        ("tauxCotisations", \.tauxCotisations),
        ("tauxCFP", \.tauxCFP),
        ("tauxVersementLiberatoire", \.tauxVersementLiberatoire),
        ("seuilFranchiseTVA", \.seuilFranchiseTVA),
        ("seuilMajoreTVA", \.seuilMajoreTVA),
        ("plafondMicro", \.plafondMicro),
        ("seuilCompteDedie", \.seuilCompteDedie),
        ("tauxCotisationsVente", \.tauxCotisationsVente),
        ("tauxVersementLiberatoireVente", \.tauxVersementLiberatoireVente),
        ("tauxCFPVente", \.tauxCFPVente),
        ("seuilFranchiseTVAVente", \.seuilFranchiseTVAVente),
        ("seuilMajoreTVAVente", \.seuilMajoreTVAVente),
        ("plafondMicroVente", \.plafondMicroVente),
        ("tauxCotisationsServiceBIC", \.tauxCotisationsServiceBIC),
        ("tauxVersementLiberatoireServiceBIC", \.tauxVersementLiberatoireServiceBIC),
        ("tauxCFPServiceBIC", \.tauxCFPServiceBIC),
        ("tauxCFPArtisan", \.tauxCFPArtisan),
        ("tauxChambreVente", \.tauxChambreVente),
        ("tauxChambreServiceBIC", \.tauxChambreServiceBIC),
        ("tauxChambreVenteArtisan", \.tauxChambreVenteArtisan),
        ("tauxChambreServiceArtisan", \.tauxChambreServiceArtisan),
    ]

    /// Paramètres de l'année, créés au besoin à partir de l'année connue la plus proche.
    static func pour(_ annee: Int, contexte: ModelContext) -> ParametresFiscaux {
        let tous = (try? contexte.fetch(FetchDescriptor<ParametresFiscaux>())) ?? []
        if let p = tous.first(where: { $0.annee == annee }) { return p }
        let p = ParametresFiscaux(annee: annee)
        if let modele = tous.min(by: { abs($0.annee - annee) < abs($1.annee - annee) }) {
            for v in valeursLegales { p[keyPath: v.chemin] = modele[keyPath: v.chemin] }
            p.pourcentageAlerteSeuil = modele.pourcentageAlerteSeuil
        }
        // Valeurs 2026 vérifiées (mémo du 14/12/2026, BIC le 22/12/2026) ; les autres années restent à confirmer.
        p.verifie = annee == 2026
        contexte.insert(p)
        return p
    }

    /// Taux d'une catégorie d'activité, en %.
    func taux(_ categorie: CategorieActivite, artisan: Bool) -> TauxActivite {
        switch categorie {
        case .liberal:
            TauxActivite(cotisations: tauxCotisations, cfp: tauxCFP, chambre: 0, impot: tauxVersementLiberatoire)
        case .vente:
            TauxActivite(cotisations: tauxCotisationsVente, cfp: artisan ? tauxCFPArtisan : tauxCFPVente,
                         chambre: artisan ? tauxChambreVenteArtisan : tauxChambreVente, impot: tauxVersementLiberatoireVente)
        case .serviceBIC:
            TauxActivite(cotisations: tauxCotisationsServiceBIC, cfp: artisan ? tauxCFPArtisan : tauxCFPServiceBIC,
                         chambre: artisan ? tauxChambreServiceArtisan : tauxChambreServiceBIC, impot: tauxVersementLiberatoireServiceBIC)
        }
    }
}

/// Taux appliqués au chiffre d'affaires d'une catégorie, en %.
struct TauxActivite: Equatable {
    var cotisations: Decimal
    var cfp: Decimal
    var chambre: Decimal
    var impot: Decimal
}

/// Déclaration de chiffre d'affaires faite sur le site de l'URSSAF.
@Model
final class DeclarationURSSAF {
    /// « 2026-11 » (mensuelle) ou « 2026-T4 » (trimestrielle).
    @Attribute(.unique) var periode: String = ""
    var dateDeclaration: Date = Date()
    var caDeclare: Decimal = 0
    var montantPaye: Decimal = 0
    var notes: String = ""

    init(periode: String) {
        self.periode = periode
    }
}

/// Période de déclaration : un mois ou un trimestre.
struct PeriodeURSSAF: Hashable, Identifiable {
    let debut: Date
    let fin: Date          // exclue
    let cle: String
    let libelle: String
    /// Date limite de déclaration et de paiement.
    let echeance: Date

    var id: String { cle }

    static func periodes(annee: Int, periodicite: PeriodiciteURSSAF, calendrier: Calendar = .current) -> [PeriodeURSSAF] {
        let pas = periodicite == .mensuelle ? 1 : 3
        let francais = Locale(identifier: "fr_FR")
        return stride(from: 1, through: 12, by: pas).map { mois in
            let debut = calendrier.date(from: DateComponents(year: annee, month: mois, day: 1))!
            let fin = calendrier.date(byAdding: .month, value: pas, to: debut)!
            // Dernier jour du mois qui suit la période.
            let echeance = calendrier.date(byAdding: .day, value: -1, to: calendrier.date(byAdding: .month, value: 1, to: fin)!)!
            if periodicite == .mensuelle {
                let nom = debut.formatted(.dateTime.month(.wide).year().locale(francais))
                return PeriodeURSSAF(debut: debut, fin: fin, cle: String(format: "%d-%02d", annee, mois),
                                     libelle: nom.prefix(1).uppercased() + nom.dropFirst(), echeance: echeance)
            } else {
                let t = (mois - 1) / 3 + 1
                return PeriodeURSSAF(debut: debut, fin: fin, cle: "\(annee)-T\(t)",
                                     libelle: "\(t == 1 ? "1er" : "\(t)e") trimestre \(annee)", echeance: echeance)
            }
        }
    }

    func contient(_ date: Date) -> Bool { date >= debut && date < fin }
}

/// Calcul des cotisations sur le chiffre d'affaires encaissé, catégorie par catégorie comme sur le formulaire de l'URSSAF.
struct CalculURSSAF: Equatable {
    struct Detail: Equatable, Identifiable {
        let categorie: CategorieActivite
        let chiffreAffaires: Decimal
        let cotisations: Decimal
        let cfp: Decimal
        let chambre: Decimal
        let impot: Decimal
        var id: CategorieActivite { categorie }
    }

    /// Une ligne par catégorie encaissée sur la période.
    let details: [Detail]

    var chiffreAffaires: Decimal { somme(\.chiffreAffaires) }
    var cotisations: Decimal { somme(\.cotisations) }
    var cfp: Decimal { somme(\.cfp) }
    /// Taxe pour frais de chambre (BIC uniquement).
    var chambre: Decimal { somme(\.chambre) }
    var impot: Decimal { somme(\.impot) }
    var total: Decimal { cotisations + cfp + chambre + impot }

    private func somme(_ chemin: KeyPath<Detail, Decimal>) -> Decimal { details.reduce(0) { $0 + $1[keyPath: chemin] } }

    /// L'URSSAF se déclare en euros entiers.
    static func caADeclarer(_ ca: Decimal) -> Decimal { Montant.arrondi(ca, decimales: 0) }

    init(ventilation: VentilationCA, parametres p: ParametresFiscaux, artisan: Bool, versementLiberatoire: Bool) {
        details = ventilation.categories.map { c in
            let base = Self.caADeclarer(ventilation[c])
            let t = p.taux(c, artisan: artisan)
            func part(_ taux: Decimal) -> Decimal { Montant.arrondi(base * taux / 100) }
            return Detail(categorie: c, chiffreAffaires: base, cotisations: part(t.cotisations), cfp: part(t.cfp),
                          chambre: part(t.chambre), impot: versementLiberatoire ? part(t.impot) : 0)
        }
    }

    init(ventilation: VentilationCA, parametres: ParametresFiscaux, entreprise: Entreprise?) {
        self.init(ventilation: ventilation, parametres: parametres, artisan: entreprise?.estArtisan ?? false,
                  versementLiberatoire: entreprise?.versementLiberatoire ?? false)
    }

    /// Recettes encaissées (hors débours) sur la période, par catégorie.
    static func ventilation(_ paiements: [Paiement], periode: PeriodeURSSAF) -> VentilationCA {
        paiements.filter { periode.contient($0.date) }.reduce(VentilationCA()) { $0 + $1.ventilation }
    }
}

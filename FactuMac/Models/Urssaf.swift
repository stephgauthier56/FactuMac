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
    var seuilFranchiseTVA: Decimal = 37_500
    var seuilMajoreTVA: Decimal = 41_250
    var plafondMicro: Decimal = 83_600
    var seuilCompteDedie: Decimal = 10_000
    /// Part d'un seuil (en %) à partir de laquelle l'accueil prévient qu'il approche.
    var pourcentageAlerteSeuil: Decimal = 80
    /// Faux tant que les valeurs n'ont pas été vérifiées pour cette année.
    var verifie: Bool = true

    init(annee: Int) {
        self.annee = annee
    }

    /// Paramètres de l'année, créés au besoin à partir de l'année connue la plus proche.
    static func pour(_ annee: Int, contexte: ModelContext) -> ParametresFiscaux {
        let tous = (try? contexte.fetch(FetchDescriptor<ParametresFiscaux>())) ?? []
        if let p = tous.first(where: { $0.annee == annee }) { return p }
        let p = ParametresFiscaux(annee: annee)
        if let modele = tous.min(by: { abs($0.annee - annee) < abs($1.annee - annee) }) {
            p.tauxCotisations = modele.tauxCotisations
            p.tauxCFP = modele.tauxCFP
            p.tauxVersementLiberatoire = modele.tauxVersementLiberatoire
            p.seuilFranchiseTVA = modele.seuilFranchiseTVA
            p.seuilMajoreTVA = modele.seuilMajoreTVA
            p.plafondMicro = modele.plafondMicro
            p.seuilCompteDedie = modele.seuilCompteDedie
            p.pourcentageAlerteSeuil = modele.pourcentageAlerteSeuil
        }
        // Valeurs 2026 vérifiées (mémo du 14/12/2026) ; les autres années restent à confirmer.
        p.verifie = annee == 2026
        contexte.insert(p)
        return p
    }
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

/// Calcul des cotisations sur le chiffre d'affaires encaissé.
struct CalculURSSAF: Equatable {
    var chiffreAffaires: Decimal
    var cotisations: Decimal
    var cfp: Decimal
    var impot: Decimal

    var total: Decimal { cotisations + cfp + impot }

    /// L'URSSAF se déclare en euros entiers.
    static func caADeclarer(_ ca: Decimal) -> Decimal {
        var entree = ca
        var sortie = Decimal()
        NSDecimalRound(&sortie, &entree, 0, .plain)
        return sortie
    }

    init(chiffreAffaires ca: Decimal, parametres p: ParametresFiscaux, versementLiberatoire: Bool) {
        let base = Self.caADeclarer(ca)
        chiffreAffaires = base
        cotisations = Montant.arrondi(base * p.tauxCotisations / 100)
        cfp = Montant.arrondi(base * p.tauxCFP / 100)
        impot = versementLiberatoire ? Montant.arrondi(base * p.tauxVersementLiberatoire / 100) : 0
    }

    /// Recettes encaissées (hors débours) sur la période.
    static func chiffreAffaires(_ paiements: [Paiement], periode: PeriodeURSSAF) -> Decimal {
        paiements.filter { periode.contient($0.date) }.reduce(0) { $0 + $1.recette }
    }
}

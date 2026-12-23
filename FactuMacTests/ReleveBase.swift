import Foundation
import SwiftData
@testable import FactuMac

/// Tout ce qu'une base contient d'important, en texte : sert à vérifier qu'une base relue par une version
/// plus récente n'a rien perdu. N'utilise que ce qui existait déjà en 1.0.0, car le même fichier sert
/// à fabriquer la base d'essai avec le code de la 1.0.0 (voir scripts/base-1.0).
@MainActor
enum ReleveBase {
    static func texte(_ contexte: ModelContext, annee: Int) throws -> String {
        func tous<T: PersistentModel>(_ type: T.Type) throws -> [T] { try contexte.fetch(FetchDescriptor<T>()) }
        func jour(_ d: Date?) -> String { d.map { String(Int($0.timeIntervalSince1970)) } ?? "–" }
        func bloc(_ titre: String, _ lignes: [String]) -> String { "## \(titre)\n" + lignes.sorted().joined(separator: "\n") }
        func ligne(_ l: Ligne) -> String {
            "\(l.ordre)/\(l.typeRaw)/\(l.designation)/\(l.quantite)/\(l.unite)/\(l.prixUnitaire)/\(l.fournisseur)/\(l.referenceFournisseur)/\(l.justificatifAuNomDuClient)/\(l.mandat?.nature ?? "–")"
        }
        let factures = try tous(Facture.self)
        let dossier = DossierComptable(factures: factures, paiements: try tous(Paiement.self), annee: annee)
        let limite = ISO8601DateFormatter().date(from: "2030-01-01T12:00:00Z")!

        return [
            "## Livre de recettes\n" + dossier.livre.csv(),
            "## Registre des factures\n" + dossier.registreCSV(),
            bloc("Entreprise", try tous(Entreprise.self).map {
                [$0.nom, $0.siret, $0.adresse, $0.codePostal, $0.ville, $0.email, $0.iban, $0.bic, $0.mentionTVA, $0.mentionPenalites,
                 $0.couleurDocuments, $0.periodiciteURSSAFBrute, "\($0.versementLiberatoire)", jour($0.dateDebutActivite),
                 "\($0.logo?.count ?? 0)"].joined(separator: "|")
            }),
            bloc("Clients", try tous(Client.self).map {
                [$0.nomAffiche, $0.siret, $0.adresse, $0.ville, $0.type.rawValue, "\($0.factures.count)", "\($0.devis.count)"].joined(separator: "|")
            }),
            bloc("Factures", factures.map { f in
                ([f.numero ?? "brouillon", f.typeRaw, f.objet, jour(f.dateEmission), jour(f.debutPrestation), jour(f.finPrestation),
                  "\(f.totaux.netAPayer)", "\(f.resteDu)", f.statutReglement(au: limite).libelle, f.nomClient, f.devis?.numero ?? "–",
                  f.factureOrigine?.numero ?? "–", f.referenceOrigine, empreinte(f.pdf), empreinte(f.emetteurFige), empreinte(f.clientFige)]
                 + f.lignesOrdonnees.map(ligne)).joined(separator: "|")
            }),
            bloc("Devis", try tous(Devis.self).map { d in
                ([d.numero ?? "brouillon", d.statutRaw, d.objet, d.delaiExecution, "\(d.pourcentageAcompte)", "\(d.totaux.total)",
                  jour(d.dateAcceptation), empreinte(d.pdf)] + d.lignesOrdonnees.map(ligne)).joined(separator: "|")
            }),
            bloc("Paiements", try tous(Paiement.self).map {
                [$0.facture?.numero ?? "–", jour($0.date), "\($0.montant)", "\($0.partDebours)", "\($0.recette)", $0.modeRaw, $0.reference,
                 "\($0.estAnnule)", "\($0.estAnnulation)", $0.libelleAnnulation].joined(separator: "|")
            }),
            bloc("Achats", try tous(Achat.self).map {
                [jour($0.date), $0.fournisseur, $0.designation, "\($0.montant)", $0.numeroFacture, "\($0.auNomDuClient)", $0.client?.nomAffiche ?? "–",
                 empreinte($0.justificatif)].joined(separator: "|")
            }),
            bloc("Catalogue", try tous(Article.self).map { "\($0.reference)|\($0.designation)|\($0.unite)|\($0.prixUnitaire)" }),
            bloc("Mandats", try tous(MandatDebours.self).map { "\($0.client?.nomAffiche ?? "–")|\($0.nature)|\($0.plafond)|\($0.montantConsomme)" }),
            bloc("Compteurs", try tous(Compteur.self).map { "\($0.serie)|\($0.dernier)" }),
            bloc("Déclarations", try tous(DeclarationURSSAF.self).map { "\($0.periode)|\($0.caDeclare)|\($0.montantPaye)|\($0.notes)" }),
            bloc("Taux", try tous(ParametresFiscaux.self).map {
                "\($0.annee)|\($0.tauxCotisations)|\($0.tauxCFP)|\($0.tauxVersementLiberatoire)|\($0.seuilFranchiseTVA)|\($0.plafondMicro)|\($0.verifie)"
            }),
        ].joined(separator: "\n\n")
    }

    /// Taille et somme de contrôle (FNV-1a) : deux contenus différents donnent deux empreintes différentes.
    private static func empreinte(_ donnees: Data?) -> String {
        guard let donnees else { return "–" }
        let somme = donnees.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return "\(donnees.count):\(String(somme, radix: 16))"
    }
}

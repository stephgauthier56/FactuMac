import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import FactuMac

/// Activités BIC et mixtes : catégories, encaissements ventilés, cotisations, seuils, documents.
@MainActor
struct ActivitesTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Camille Exemple"
        entreprise.siret = "73282932000074"
        entreprise.adresse = "1 rue de la Paix"
        entreprise.codePostal = "56000"
        entreprise.ville = "Vannes"
        contexte.insert(entreprise)
        client = Client()
        client.raisonSociale = "Boulangerie Martin"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        contexte.insert(client)
    }

    private func jour(_ mois: Int, _ jour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: mois, day: jour, hour: 12))!
    }

    private func brouillon(_ lignes: [(CategorieActivite?, Decimal)]) -> Facture {
        let f = Facture(client: client)
        contexte.insert(f)
        for (c, prix) in lignes {
            let l = f.ajouterLigne(.prestation)
            l.designation = "Ligne"
            l.prixUnitaire = prix
            l.categorie = c
        }
        return f
    }

    private func emettre(_ f: Facture) throws { try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: jour(11, 2)) }

    private func devisMixte() throws -> Devis {
        let d = Devis(client: client)
        contexte.insert(d)
        d.pourcentageAcompte = 30
        for (c, prix) in [(CategorieActivite.vente, Decimal(1000)), (.serviceBIC, 500)] {
            let l = d.ajouterLigne(.prestation)
            l.designation = "Ligne"
            l.prixUnitaire = prix
            l.categorie = c
        }
        try Emission.finaliser(d, entreprise: entreprise, contexte: contexte, le: jour(10, 1))
        d.statut = .accepte
        return d
    }

    // MARK: Répartition

    @Test func laRepartitionTombeToujoursJuste() {
        let v = VentilationCA(vente: 100, serviceBIC: 100, liberal: 100)
        let r = v.repartir(100)
        #expect(r.total == 100)
        #expect(r.categories.count == 3)
        #expect(VentilationCA(vente: 300, liberal: 100).repartir(-200) == VentilationCA(vente: -150, liberal: -50))
        #expect(VentilationCA().repartir(50) == VentilationCA(liberal: 50))
    }

    // MARK: BNC inchangé

    @Test func uneActiviteLiberaleResteEnBNC() throws {
        let f = brouillon([(nil, 800)])
        try emettre(f)
        let p = try Encaissement.enregistrer(800, sur: f, le: jour(11, 20), mode: .virement, contexte: contexte)
        #expect(p.ventilation == VentilationCA(liberal: 800))
        #expect(p.nature == "Prestation")
        let contenu = ContenuDocument(facture: f, entreprise: entreprise)
        #expect(contenu.mentions.contains("Nature des opérations : prestations de services."))
        #expect(contenu.totaux.first?.libelle == "Total prestations HT")
        #expect(String(decoding: FacturXML.xml(facture: f, entreprise: entreprise), as: UTF8.self).contains("<ram:ID>S1</ram:ID>"))
        #expect(!LivreRecettes(paiements: [p], annee: 2026).csv().contains("Dont"))
    }

    @Test func changerDActiviteNeModifiePasLesFacturesEmises() throws {
        let f = brouillon([(nil, 800)])
        try emettre(f)
        entreprise.activite = .vente
        let p = try Encaissement.enregistrer(800, sur: f, le: jour(11, 20), mode: .virement, contexte: contexte)
        #expect(p.ventilation.liberal == 800)
        // Facture émise avant la 1.3 : ses lignes n'ont pas de catégorie.
        f.lignes[0].categorieRaw = ""
        #expect(f.ventilation == VentilationCA(liberal: 800))
        #expect(ContenuDocument(facture: f, entreprise: entreprise).mentions.contains("Nature des opérations : prestations de services."))
    }

    // MARK: Encaissements ventilés

    @Test func unPaiementPartielMixteEstReparti() throws {
        entreprise.activite = .vente
        entreprise.activiteMixte = true
        let f = brouillon([(nil, 600), (.serviceBIC, 400)])
        try emettre(f)
        let p = try Encaissement.enregistrer(500, sur: f, le: jour(11, 20), mode: .carte, contexte: contexte)
        #expect(p.ventilation == VentilationCA(vente: 300, serviceBIC: 200))
        #expect(p.nature == "Vente et prestation")
        let a = try Encaissement.annuler(p, le: jour(11, 21), contexte: contexte)
        #expect((p.ventilation + a.ventilation) == VentilationCA())
    }

    @Test func acompteEtSoldeMixtes() throws {
        let d = try devisMixte()
        let acompte = Conversion.acompte(depuis: d, entreprise: entreprise, contexte: contexte)
        #expect(acompte.lignes.count == 2)
        #expect(acompte.totaux.netAPayer == 450)
        try Emission.emettre(acompte, entreprise: entreprise, contexte: contexte, le: jour(10, 2))
        let p1 = try Encaissement.enregistrer(450, sur: acompte, le: jour(10, 5), mode: .virement, contexte: contexte)
        #expect(p1.ventilation == VentilationCA(vente: 300, serviceBIC: 150))

        let solde = Conversion.solde(depuis: d, entreprise: entreprise, contexte: contexte)
        try Emission.emettre(solde, entreprise: entreprise, contexte: contexte, le: jour(11, 2))
        let p2 = try Encaissement.enregistrer(solde.resteDu, sur: solde, le: jour(11, 5), mode: .virement, contexte: contexte)
        #expect((p1.ventilation + p2.ventilation) == VentilationCA(vente: 1000, serviceBIC: 500))

        let avoir = Conversion.avoir(depuis: solde, contexte: contexte)
        #expect(avoir.totaux.netAPayer == 1050)
        #expect(avoir.ventilation == VentilationCA(vente: 700, serviceBIC: 350))
    }

    // MARK: URSSAF

    @Test func cotisationsParCategorie() {
        let p = ParametresFiscaux.pour(2026, contexte: contexte)
        let v = VentilationCA(vente: 1000, serviceBIC: 1000, liberal: 1000)
        let commercant = CalculURSSAF(ventilation: v, parametres: p, artisan: false, versementLiberatoire: true)
        #expect(commercant.details.map(\.cotisations) == [123, 212, 256])
        #expect(commercant.details.map(\.cfp) == [1, 2, 2])
        #expect(commercant.details.map(\.chambre) == [Decimal(string: "0.15")!, Decimal(string: "0.44")!, 0])
        #expect(commercant.details.map(\.impot) == [10, 17, 22])
        let artisan = CalculURSSAF(ventilation: v, parametres: p, artisan: true, versementLiberatoire: false)
        #expect(artisan.details.map(\.cfp) == [3, 3, 2])
        #expect(artisan.details.map(\.chambre) == [Decimal(string: "2.2")!, Decimal(string: "4.8")!, 0])
        #expect(artisan.impot == 0)
    }

    // MARK: Seuils

    @Test func seuilsSelonLActivite() {
        let p = ParametresFiscaux.pour(2026, contexte: contexte)
        let services = GroupeSeuils.groupes(VentilationCA(liberal: 10), parametres: p, activite: .liberal)
        #expect(services.map(\.plafondMicro) == [83_600])
        let ventes = GroupeSeuils.groupes(VentilationCA(), parametres: p, activite: .vente)
        #expect(ventes.map(\.franchiseTVA) == [85_000])
        let mixte = GroupeSeuils.groupes(VentilationCA(vente: 50_000, serviceBIC: 20_000, liberal: 5_000), parametres: p, activite: .vente)
        #expect(mixte.map(\.chiffreAffaires) == [75_000, 25_000])
        #expect(mixte.map(\.plafondMicro) == [203_100, 83_600])
    }

    @Test func enMixteLAlerteLaPlusGraveEstMontree() {
        let p = ParametresFiscaux.pour(2026, contexte: contexte)
        let paiement = Paiement(facture: nil, date: jour(1, 15), montant: 60_000, mode: .virement)
        paiement.ventilation = VentilationCA(vente: 20_000, serviceBIC: 40_000)
        let t = TableauDeBord(jour: jour(12, 15), paiements: [paiement], factures: [], devis: [])
        let alertes = t.alertesSeuils(p, activite: .serviceBIC)
        // Total 60 000 € sous 85 000 €, mais 40 000 € de services au-delà de 37 500 €.
        #expect(alertes.first?.seuil == .franchiseTVA)
        #expect(alertes.first?.niveau == .depasse)
        #expect(alertes.first?.portee == .services)
        #expect(alertes.filter { $0.seuil != .plafondMicro }.count == 1)
    }

    // MARK: Documents

    @Test func mentionsEtCadreDUneVente() throws {
        entreprise.activite = .vente
        let vente = brouillon([(nil, 100)])
        #expect(ContenuDocument(facture: vente, entreprise: entreprise).mentions.contains("Nature des opérations : livraisons de biens."))
        try emettre(vente)
        #expect(String(decoding: FacturXML.xml(facture: vente, entreprise: entreprise), as: UTF8.self).contains("<ram:ID>B1</ram:ID>"))
        let mixte = brouillon([(nil, 100), (.liberal, 50)])
        try emettre(mixte)
        let xml = String(decoding: FacturXML.xml(facture: mixte, entreprise: entreprise), as: UTF8.self)
        #expect(xml.contains("<ram:ID>M1</ram:ID>"))
        #expect(xml.contains("livraisons de biens et prestations de services"))
    }

    @Test func dossierEtLivreDistinguentLesActivites() throws {
        let f = brouillon([(.vente, 600), (.serviceBIC, 300), (.liberal, 100)])
        try emettre(f)
        let p = try Encaissement.enregistrer(1000, sur: f, le: jour(11, 20), mode: .virement, contexte: contexte)
        let recap = DossierComptable(factures: [f], paiements: [p], annee: 2026).recapitulatif(entreprise: entreprise)
        for c in ["5KO", "5KP", "5HQ"] { #expect(recap.contains("case \(c)")) }
        entreprise.versementLiberatoire = true
        let recapVL = DossierComptable(factures: [f], paiements: [p], annee: 2026).recapitulatif(entreprise: entreprise)
        for c in ["5TA", "5TB", "5TE"] { #expect(recapVL.contains("case \(c)")) }
        let csv = LivreRecettes(paiements: [p], annee: 2026).csv()
        #expect(csv.contains("Dont Ventes;Dont Services BIC;Dont Libéral BNC"))
        #expect(csv.contains("F-2026-0001;600,00;300,00;100,00"))
    }

    @Test func larticleDonneSaCategorieALaLigne() {
        let a = Article(reference: "TH", designation: "Thé", prixUnitaire: 8)
        a.categorie = .vente
        let l = Ligne()
        l.appliquer(a)
        #expect(l.categorie == .vente)
        #expect(l.copie().categorie == .vente)
    }

    // MARK: Fichier de taux

    private let cle = Curve25519.Signing.PrivateKey()

    private func fichier(_ version: String, cotisationsVente: String = "12.4", sans absente: String? = nil) throws -> (Data, String) {
        let modele = ParametresFiscaux(annee: 2027)
        var valeurs = Dictionary(uniqueKeysWithValues: ParametresFiscaux.valeursLegales.map { ($0.nom, "\(modele[keyPath: $0.chemin])") })
        valeurs["tauxCotisationsVente"] = cotisationsVente
        if let absente { valeurs[absente] = nil }
        let donnees = try JSONSerialization.data(withJSONObject: ["version": version, "annees": ["2027": valeurs]])
        return (donnees, try cle.signature(for: donnees).base64EncodedString())
    }

    private var clePublique: String { cle.publicKey.rawRepresentation.base64EncodedString() }

    @Test func lesTauxPubliesRemplissentUneAnneeAVerifier() throws {
        let p2026 = ParametresFiscaux.pour(2026, contexte: contexte)
        let p = ParametresFiscaux.pour(2027, contexte: contexte)
        let (d, s) = try fichier("2027-01-05")
        let f = try FichierTaux(donnees: d, signature: s, clePublique: clePublique)
        #expect(f.appliquer(a: [p2026, p]) == [2027])
        #expect(p.tauxCotisationsVente == Decimal(string: "12.4")!)
        #expect(p.tauxCotisations == Decimal(string: "25.6")!)
        #expect(p.verifie)
        #expect(f.appliquer(a: [p]).isEmpty)
        let (d2, s2) = try fichier("2027-02-01", cotisationsVente: "12.5")
        #expect(try FichierTaux(donnees: d2, signature: s2, clePublique: clePublique).appliquer(a: [p]) == [2027])
        // Modifiée à la main (version effacée) : plus jamais remplacée.
        p.versionTaux = ""
        let (d3, s3) = try fichier("2027-03-01", cotisationsVente: "13")
        #expect(try FichierTaux(donnees: d3, signature: s3, clePublique: clePublique).appliquer(a: [p]).isEmpty)
        #expect(p.tauxCotisationsVente == Decimal(string: "12.5")!)
    }

    @Test func unFichierDeTauxDouteuxEstRefuse() throws {
        let (d, s) = try fichier("2027-01-05")
        let autre = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(throws: FichierTaux.Erreur.self) { try FichierTaux(donnees: d, signature: s, clePublique: autre) }
        #expect(throws: FichierTaux.Erreur.self) { try FichierTaux(donnees: d + Data(" ".utf8), signature: s, clePublique: clePublique) }
        let (d2, s2) = try fichier("2027-01-05", sans: "tauxCFP")
        #expect(throws: FichierTaux.Erreur.self) { try FichierTaux(donnees: d2, signature: s2, clePublique: clePublique) }
        let (d3, s3) = try fichier("2027-01-05", cotisationsVente: "120")
        #expect(throws: FichierTaux.Erreur.self) { try FichierTaux(donnees: d3, signature: s3, clePublique: clePublique) }
    }
}

import Foundation
import SwiftData
import Testing
@testable import FactuMac

struct TotauxTests {
    @Test func lesDeboursSontHorsChiffreDAffaires() {
        let lignes = [
            Ligne(type: .prestation, designation: "Site vitrine", quantite: 1, prixUnitaire: 1200),
            Ligne(type: .frais, designation: "Nom de domaine", quantite: 1, prixUnitaire: 12),
            Ligne(type: .debours, designation: "Hébergement", quantite: 1, prixUnitaire: Decimal(string: "89.90")!),
        ]
        let t = Totaux(lignes: lignes)
        #expect(t.prestations == 1212)
        #expect(t.debours == Decimal(string: "89.90")!)
        #expect(t.netAPayer == Decimal(string: "1301.90")!)
    }

    @Test func lesMontantsSontArrondisAuCentime() {
        let l = Ligne(designation: "Heures", quantite: Decimal(string: "1.5")!, prixUnitaire: Decimal(string: "33.333")!)
        #expect(l.montant == Decimal(string: "50")!)
    }

    @Test func leSoldeDeduitLesAcomptes() {
        let t = Totaux(prestations: 1000, debours: 50, acomptes: 300)
        #expect(t.netAPayer == 750)
    }
}

struct NumerotationTests {
    @Test func formatDesNumeros() {
        #expect(Numerotation.formater(serie: "F-2026", rang: 7) == "F-2026-0007")
        #expect(Numerotation.decomposer("F-2026-0042")! == ("F-2026", 42))
    }

    @Test func uneSerieContinueNAAucuneAnomalie() {
        #expect(Numerotation.anomalies(["F-2026-0002", "F-2026-0001", "F-2027-0001"]).isEmpty)
    }

    @Test func lesTrousEtDoublonsSontSignales() {
        let a = Numerotation.anomalies(["F-2026-0001", "F-2026-0003", "F-2026-0003"])
        #expect(a.contains("F-2026-0002 manquant"))
        #expect(a.contains("F-2026-0003 en double"))
    }
}

@MainActor
struct EmissionTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Stéphane Exemple"
        entreprise.siret = "73282932000074"
        entreprise.adresse = "1 rue de la Paix"
        entreprise.codePostal = "75002"
        entreprise.ville = "Paris"
        contexte.insert(entreprise)
        client = Client()
        client.raisonSociale = "Boulangerie Martin"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        contexte.insert(client)
    }

    private func facture(_ montant: Decimal = 500) -> Facture {
        let f = Facture(client: client)
        contexte.insert(f)
        f.ajouterLigne(.prestation)
        f.lignes[0].designation = "Gestion des réseaux sociaux"
        f.lignes[0].prixUnitaire = montant
        return f
    }

    @Test func lEmissionAttribueDesNumerosContinus() throws {
        let date = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!
        let f1 = facture(), f2 = facture()
        try Emission.emettre(f1, entreprise: entreprise, contexte: contexte, le: date)
        try Emission.emettre(f2, entreprise: entreprise, contexte: contexte, le: date)
        #expect(f1.numero == "F-2026-0001")
        #expect(f2.numero == "F-2026-0002")
        #expect(f1.estEmise)
        #expect(f1.pdf?.prefix(4) == Data("%PDF".utf8))
        #expect(Coordonnees.decode(f1.clientFige)?.nom == "Boulangerie Martin")
    }

    @Test func uneFactureIncompleteNeConsommePasDeNumero() throws {
        let date = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!
        let vide = Facture(client: client)
        contexte.insert(vide)
        #expect(throws: ErreurEmission.self) { try Emission.emettre(vide, entreprise: entreprise, contexte: contexte, le: date) }
        #expect(vide.numero == nil)
        let f = facture()
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: date)
        #expect(f.numero == "F-2026-0001")
    }

    @Test func unClientProSansSIRETBloqueLEmission() {
        client.siret = ""
        #expect(Validation.problemes(facture: facture(), entreprise: entreprise)
            .contains("Le SIRET du client professionnel est absent ou invalide."))
    }

    @Test func unDeboursExigeMandatJustificatifEtPlafond() throws {
        let f = facture()
        let d = f.ajouterLigne(.debours)
        d.designation = "Hébergement annuel"
        d.prixUnitaire = 120
        d.fournisseur = "OVH"
        d.referenceFournisseur = "FR123"
        var p = Validation.problemesDebours(lignes: f.lignes, client: client)
        #expect(p.contains { $0.contains("aucun mandat") })

        let mandat = MandatDebours(client: client, nature: "Hébergement", plafond: 100)
        contexte.insert(mandat)
        d.mandat = mandat
        p = Validation.problemesDebours(lignes: f.lignes, client: client)
        #expect(p.contains { $0.contains("au nom du client") })
        #expect(p.contains { $0.contains("serait dépassé") })

        d.justificatifAuNomDuClient = true
        mandat.plafond = 200
        #expect(Validation.problemesDebours(lignes: f.lignes, client: client).isEmpty)
    }

    @Test func acompteEtSoldeDUnDevis() throws {
        let date = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!
        let devis = Devis(client: client)
        contexte.insert(devis)
        devis.pourcentageAcompte = 30
        let l = devis.ajouterLigne(.prestation)
        l.designation = "Site vitrine"
        l.prixUnitaire = 1000
        try Emission.finaliser(devis, entreprise: entreprise, contexte: contexte, le: date)
        #expect(devis.numero == "D-2026-0001")
        devis.statut = .accepte

        let acompte = Conversion.acompte(depuis: devis, entreprise: entreprise, contexte: contexte)
        #expect(acompte.totaux.netAPayer == 300)
        try Emission.emettre(acompte, entreprise: entreprise, contexte: contexte, le: date)

        let solde = Conversion.solde(depuis: devis, entreprise: entreprise, contexte: contexte)
        #expect(solde.acomptesDeduits.map(\.numero) == ["F-2026-0001"])
        #expect(solde.totaux.netAPayer == 700)
        try Emission.emettre(solde, entreprise: entreprise, contexte: contexte, le: date)
        #expect(solde.numero == "F-2026-0002")
        // Les acomptes déduits sont figés à l'émission.
        #expect(solde.acomptesFiges != nil)

        let avoir = Conversion.avoir(depuis: solde, contexte: contexte)
        #expect(avoir.totaux.netAPayer == 700)
        #expect(avoir.referenceOrigine.hasPrefix("F-2026-0002"))
    }

    @Test func unAcompteAnnuleParUnAvoirNEstPlusDeduit() throws {
        let date = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!
        let devis = Devis(client: client)
        contexte.insert(devis)
        devis.pourcentageAcompte = 30
        let l = devis.ajouterLigne(.prestation)
        l.designation = "Site vitrine"
        l.prixUnitaire = 1000
        try Emission.finaliser(devis, entreprise: entreprise, contexte: contexte, le: date)
        devis.statut = .accepte
        let acompte = Conversion.acompte(depuis: devis, entreprise: entreprise, contexte: contexte)
        try Emission.emettre(acompte, entreprise: entreprise, contexte: contexte, le: date)
        let solde = Conversion.solde(depuis: devis, entreprise: entreprise, contexte: contexte)

        // Avoir partiel de 100 € : il ne reste que 200 € d'acompte à déduire.
        let partiel = Conversion.avoir(depuis: acompte, contexte: contexte)
        partiel.lignesOrdonnees[0].prixUnitaire = 100
        #expect(solde.totaux.netAPayer == 700)
        try Emission.emettre(partiel, entreprise: entreprise, contexte: contexte, le: date)
        #expect(solde.totaux.netAPayer == 800)
        #expect(solde.ventilation.total == 800)

        // Le reste de l'acompte est annulé : le solde redevient le prix total.
        let reste = Conversion.avoir(depuis: acompte, contexte: contexte)
        reste.lignesOrdonnees[0].prixUnitaire = 200
        try Emission.emettre(reste, entreprise: entreprise, contexte: contexte, le: date)
        #expect(devis.facturesAcompteEmises.isEmpty)
        #expect(solde.acomptesDeduits.isEmpty)
        #expect(solde.totaux.netAPayer == 1000)
    }

    @Test func unAvoirNeDepassePasLaFacture() throws {
        let f = facture()
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte)
        let premier = Conversion.avoir(depuis: f, contexte: contexte)
        let second = Conversion.avoir(depuis: f, contexte: contexte)
        #expect(Validation.problemes(facture: second, entreprise: entreprise).isEmpty)
        try Emission.emettre(premier, entreprise: entreprise, contexte: contexte)
        #expect(Validation.problemes(facture: second, entreprise: entreprise).contains { $0.contains("dépasse ce qui reste facturé") })

        // Un remboursement se fait en plusieurs fois, sans dépasser l'avoir.
        #expect(premier.resteARembourser == premier.totaux.netAPayer)
        try Encaissement.enregistrer(1, sur: premier, le: Date(), mode: .virement, contexte: contexte)
        #expect(premier.resteARembourser == premier.totaux.netAPayer - 1)
        #expect(throws: Encaissement.Erreur.self) {
            try Encaissement.enregistrer(premier.totaux.netAPayer, sur: premier, le: Date(), mode: .virement, contexte: contexte)
        }
    }

    @Test func lIndemniteDe40EurosSeulementPourUnPro() {
        let pro = ContenuDocument(facture: facture(), entreprise: entreprise)
        #expect(pro.mentions.contains { $0.contains("40 €") })
        #expect(pro.mentions.contains(MentionTVA.enVigueur(le: Date())))

        client.type = .particulier
        let particulier = ContenuDocument(facture: facture(), entreprise: entreprise)
        #expect(!particulier.mentions.contains { $0.contains("40 €") })
    }
}

@MainActor
struct MentionTVATests {
    private func jour(_ a: Int, _ m: Int, _ j: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: a, month: m, day: j, hour: 12))!
    }

    @Test func laMentionChangeAu1erJanvier2027() {
        let e = Entreprise()
        #expect(e.mentionTVA(le: jour(2026, 12, 31)) == "TVA non applicable, art. 293 B du CGI")
        #expect(e.mentionTVA(le: jour(2027, 1, 1)) == "TVA non applicable, art. L. 233-3 du CIBS")
        for saisie in ["", "TVA non applicable, article 293 B du CGI", "TVA non applicable, article L.233-3 du CIBS"] {
            e.mentionTVA = saisie
            #expect(e.mentionTVA(le: jour(2026, 6, 1)) == MentionTVA.cgi)
            #expect(e.mentionTVA(le: jour(2027, 6, 1)) == MentionTVA.cibs)
        }
    }

    @Test func unTextePersonnaliseEstGarde() {
        let e = Entreprise()
        e.mentionTVA = "Franchise en base de TVA (art. 293 B du CGI)"
        #expect(e.mentionTVA(le: jour(2027, 6, 1)) == "Franchise en base de TVA (art. 293 B du CGI)")
    }

    /// Le PDF et le Factur-X d'une facture portent la mention de sa date d'émission, même relus plus tard.
    @Test func laFactureGardeLaMentionDeSaDate() {
        let e = Entreprise()
        for (date, attendue, autre) in [(jour(2026, 12, 31), MentionTVA.cgi, MentionTVA.cibs),
                                        (jour(2027, 1, 1), MentionTVA.cibs, MentionTVA.cgi)] {
            let f = Facture(type: .standard, client: nil)
            f.dateEmission = date
            f.estEmise = true
            #expect(ContenuDocument(facture: f, entreprise: e).mentions.contains(attendue))
            let xml = String(decoding: FacturXML.xml(facture: f, entreprise: e), as: UTF8.self)
            #expect(xml.contains(attendue) && !xml.contains(autre))
        }
    }
}

struct UniteTests {
    @Test func lUniteSAccordeAvecLaQuantite() {
        #expect(ContenuDocument.unite("heure", quantite: 3) == "heures")
        #expect(ContenuDocument.unite("heure", quantite: Decimal(string: "1.5")!) == "heure")
        #expect(ContenuDocument.unite("jour", quantite: 2) == "jours")
        #expect(ContenuDocument.unite("demi-journée", quantite: 4) == "demi-journées")
        #expect(ContenuDocument.unite("mois", quantite: 6) == "mois")
        #expect(ContenuDocument.unite("h", quantite: 3) == "h")
        #expect(ContenuDocument.unite("jour homme", quantite: 3) == "jour homme")
        #expect(ContenuDocument.unite("", quantite: 3) == "")
    }
}

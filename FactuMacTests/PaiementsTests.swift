import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct PaiementsTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let calendrier = Calendar.current

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Stéphane Exemple"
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

    private func jour(_ texte: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = calendrier.timeZone
        return f.date(from: texte)!
    }

    private func factureEmise(prestation: Decimal, debours: Decimal = 0, le date: String = "2026-11-02") throws -> Facture {
        let f = Facture(client: client)
        contexte.insert(f)
        let l = f.ajouterLigne(.prestation)
        l.designation = "Site"
        l.prixUnitaire = prestation
        if debours > 0 {
            let m = MandatDebours(client: client, nature: "Hébergement", plafond: 1000)
            contexte.insert(m)
            let d = f.ajouterLigne(.debours)
            d.designation = "Hébergement"
            d.prixUnitaire = debours
            d.fournisseur = "OVH"
            d.referenceFournisseur = "X1"
            d.justificatifAuNomDuClient = true
            d.mandat = m
        }
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: jour(date))
        return f
    }

    @Test func statutsDeReglement() throws {
        let f = try factureEmise(prestation: 1000)
        #expect(f.statutReglement(au: jour("2026-11-10")) == .aPayer)
        #expect(f.statutReglement(au: jour("2026-12-20")) == .enRetard)
        try Encaissement.enregistrer(400, sur: f, le: jour("2026-11-15"), mode: .wero, contexte: contexte)
        #expect(f.statutReglement(au: jour("2026-11-20")) == .partielle)
        #expect(f.resteDu == 600)
        #expect(throws: Encaissement.Erreur.self) {
            try Encaissement.enregistrer(601, sur: f, le: jour("2026-11-16"), mode: .carte, contexte: contexte)
        }
        try Encaissement.enregistrer(600, sur: f, le: jour("2026-11-16"), mode: .virement, contexte: contexte)
        #expect(f.statutReglement(au: jour("2026-12-20")) == .payee)
    }

    @Test func lesDeboursSontExclusDesRecettes() throws {
        let f = try factureEmise(prestation: 900, debours: 100)
        let p = try Encaissement.enregistrer(1000, sur: f, le: jour("2026-11-20"), mode: .virement, contexte: contexte)
        #expect(p.partDebours == 100)
        #expect(p.recette == 900)
    }

    @Test func uneAnnulationContrePasseLEncaissement() throws {
        let f = try factureEmise(prestation: 500)
        let p = try Encaissement.enregistrer(500, sur: f, le: jour("2026-11-20"), mode: .carte, contexte: contexte)
        let a = try Encaissement.annuler(p, le: jour("2026-11-21"), contexte: contexte)
        #expect(a.montant == -500)
        #expect(p.estAnnule)
        #expect(f.resteDu == 500)
        let livre = LivreRecettes(paiements: [p, a], annee: 2026)
        #expect(livre.ecritures.count == 2)
        #expect(livre.total == 0)
    }

    @Test func unAvoirReduitLeResteDu() throws {
        let f = try factureEmise(prestation: 500)
        let avoir = Conversion.avoir(depuis: f, contexte: contexte)
        avoir.lignes[0].prixUnitaire = 200
        try Emission.emettre(avoir, entreprise: entreprise, contexte: contexte, le: jour("2026-11-05"))
        #expect(f.montantAvoirs == 200)
        #expect(f.resteDu == 300)
    }

    @Test func livreDeRecettesChronologiqueEtCSV() throws {
        let f = try factureEmise(prestation: Decimal(string: "1234.5")!)
        try Encaissement.enregistrer(Decimal(string: "234.5")!, sur: f, le: jour("2026-12-01"), mode: .wero, contexte: contexte)
        try Encaissement.enregistrer(1000, sur: f, le: jour("2026-11-30"), mode: .virement, contexte: contexte)
        let livre = LivreRecettes(paiements: f.paiements, annee: 2026)
        #expect(livre.ecritures.map(\.mode) == ["Virement", "Wero"])
        #expect(livre.totauxMensuels()[10].recettes == 1000)
        #expect(livre.totauxTrimestriels()[3].recettes == Decimal(string: "1234.5")!)
        let csv = livre.csv()
        #expect(csv.contains("30/11/2026;Boulangerie Martin;Prestation;1000,00;0,00;Virement;F-2026-0001"))
        #expect(livre.pdf(entreprise: entreprise).prefix(4) == Data("%PDF".utf8))
    }

    @Test func dossierComptableAnnuel() throws {
        let f = try factureEmise(prestation: 900, debours: 100)
        try Encaissement.enregistrer(1000, sur: f, le: jour("2026-11-20"), mode: .virement, contexte: contexte)
        let avoir = Conversion.avoir(depuis: try factureEmise(prestation: 500, le: "2026-11-03"), contexte: contexte)
        avoir.lignes[0].prixUnitaire = 200
        try Emission.emettre(avoir, entreprise: entreprise, contexte: contexte, le: jour("2026-11-05"))
        let toutes = try contexte.fetch(FetchDescriptor<Facture>())
        let dossier = DossierComptable(factures: toutes, paiements: f.paiements, annee: 2026)
        #expect(dossier.factures.map(\.numero) == ["F-2026-0001", "F-2026-0002", "F-2026-0003"])
        #expect(dossier.anomaliesNumerotation.isEmpty)
        let registre = dossier.registreCSV()
        #expect(registre.contains("F-2026-0001;02/11/2026;Facture;Boulangerie Martin;900,00;100,00;1000,00;0,00;1000,00;1000,00;0,00;"))
        #expect(registre.contains("F-2026-0003;05/11/2026;Avoir;Boulangerie Martin;-200,00;0,00;-200,00;0,00;-200,00;;;F-2026-0002"))
        #expect(registre.contains(";;;Total 2026;1200,00;100,00;1300,00;;;;;"))
        #expect(dossier.recapitulatif(entreprise: entreprise).contains("case 5HQ"))
        entreprise.versementLiberatoire = true
        let recap = dossier.recapitulatif(entreprise: entreprise)
        #expect(recap.contains("case 5TE"))
        #expect(recap.contains("continue, de F-2026-0001 à F-2026-0003"))
        let racine = dossier.dossier(entreprise: entreprise)
        #expect(racine.fileWrappers?["Factures 2026"]?.fileWrappers?.count == 3)
        #expect(racine.fileWrappers?["Registre des factures 2026.csv"] != nil)
        #expect(DossierComptable(factures: toutes, paiements: [], annee: 2025).factures.isEmpty)
    }

    @Test func periodesEtEcheances() {
        let mois = PeriodeURSSAF.periodes(annee: 2026, periodicite: .mensuelle)
        #expect(mois.count == 12)
        #expect(mois[0].cle == "2026-01")
        #expect(calendrier.dateComponents([.year, .month, .day], from: mois[0].echeance) == DateComponents(year: 2026, month: 2, day: 28))
        #expect(calendrier.dateComponents([.year, .month, .day], from: mois[11].echeance) == DateComponents(year: 2027, month: 1, day: 31))
        let trimestres = PeriodeURSSAF.periodes(annee: 2026, periodicite: .trimestrielle)
        #expect(trimestres.map(\.cle) == ["2026-T1", "2026-T2", "2026-T3", "2026-T4"])
        #expect(calendrier.dateComponents([.month, .day], from: trimestres[0].echeance) == DateComponents(month: 4, day: 30))
        #expect(calendrier.dateComponents([.month, .day], from: trimestres[2].echeance) == DateComponents(month: 10, day: 31))
    }

    @Test func calculDesCotisations() {
        let p = ParametresFiscaux.pour(2026, contexte: contexte)
        let c = CalculURSSAF(ventilation: VentilationCA(liberal: Decimal(string: "1000.40")!), parametres: p, artisan: false, versementLiberatoire: true)
        #expect(c.chiffreAffaires == 1000)
        #expect(c.cotisations == 256)
        #expect(c.cfp == 2)
        #expect(c.impot == 22)
        let sansVL = CalculURSSAF(ventilation: VentilationCA(liberal: 1000), parametres: p, artisan: false, versementLiberatoire: false)
        #expect(sansVL.total == 258)
    }

    @Test func lesParametresDUneNouvelleAnneeSontARevoir() {
        let p2026 = ParametresFiscaux.pour(2026, contexte: contexte)
        p2026.tauxCotisations = 26
        let p2027 = ParametresFiscaux.pour(2027, contexte: contexte)
        #expect(p2027.tauxCotisations == 26)
        #expect(!p2027.verifie)
        #expect(p2026.verifie)
    }
}

import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct RelancesTests {
    let contexte: ModelContext
    let facture: Facture
    let regles = ReglesRelance(premiere: 3, intervalle: 14)
    let base = UUID()

    /// Facture de 100 € émise le 1er décembre 2026, échue le 31.
    init() throws {
        contexte = ModelContext(try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let e = Entreprise.courante(contexte)
        e.nom = "Stéphane Exemple"
        e.siret = "73282932000074"
        e.adresse = "1 rue de la Paix"
        e.codePostal = "56000"
        e.ville = "Vannes"
        let c = Client()
        c.raisonSociale = "Boulangerie Martin"
        c.siret = "55203253400646"
        c.adresse = "2 place du Marché"
        c.codePostal = "56000"
        c.ville = "Vannes"
        contexte.insert(c)
        facture = Facture(client: c)
        contexte.insert(facture)
        let l = facture.ajouterLigne(.prestation)
        l.designation = "Site"
        l.prixUnitaire = 100
        try Emission.emettre(facture, entreprise: e, contexte: contexte, le: jourDeTest("2026-12-01"))
    }

    @Test func rythmeDesRelances() throws {
        #expect(facture.prochaineRelance(regles) == jourDeTest("2027-01-03"))
        #expect(!facture.estARelancer(regles, au: jourDeTest("2027-01-02")))
        #expect(facture.estARelancer(regles, au: jourDeTest("2027-01-03")))
        facture.relances = [jourDeTest("2027-01-04")]
        #expect(!facture.estARelancer(regles, au: jourDeTest("2027-01-10")))
        #expect(facture.prochaineRelance(regles) == jourDeTest("2027-01-18"))
        try Encaissement.enregistrer(100, sur: facture, le: jourDeTest("2027-01-12"), mode: .virement, contexte: contexte)
        #expect(facture.prochaineRelance(regles) == nil)
    }

    @Test func lAccueilNeProposeQueLesRelancesDues() {
        facture.relances = [jourDeTest("2027-01-04")]
        func tableau(_ date: String) -> TableauDeBord {
            TableauDeBord(jour: jourDeTest(date), paiements: [], factures: [facture], devis: [], regles: regles)
        }
        #expect(tableau("2027-01-10").enRetard.count == 1)
        #expect(tableau("2027-01-10").aRelancer.isEmpty)
        #expect(tableau("2027-01-18").aRelancer.count == 1)
    }

    @Test func leTonSuitLeNombreDeRelances() {
        #expect(EnvoiCourriel.suiteRelance(facture, rang: 1).isEmpty)
        #expect(!EnvoiCourriel.suiteRelance(facture, rang: 2).contains("40 €"))
        #expect(EnvoiCourriel.suiteRelance(facture, rang: 3).contains("40 €"))
        facture.client?.type = .particulier
        #expect(!EnvoiCourriel.suiteRelance(facture, rang: 3).contains("40 €"))
    }

    @Test func planDesRappels() throws {
        let r = FactureRecurrente(client: facture.client)
        contexte.insert(r)
        r.planifier(jourDeTest("2027-01-01"))
        r.active = true
        func plan(_ date: String) -> [Rappel] {
            Rappels.plan(factures: [facture], recurrences: [r], regles: regles, base: base, maintenant: jourDeTest(date))
        }
        let avant = plan("2026-12-23")
        #expect(avant.count == 2)
        #expect(avant.map { Calendar.current.component(.day, from: $0.date) } == [1, 3])
        #expect(avant.allSatisfy { $0.identifiant.hasPrefix(Rappels.prefixe(base: base)) && Calendar.current.component(.hour, from: $0.date) == 9 })
        #expect(plan("2027-01-02").count == 1)
        try Encaissement.enregistrer(100, sur: facture, le: jourDeTest("2026-12-20"), mode: .virement, contexte: contexte)
        #expect(plan("2027-01-02").isEmpty)
    }
}

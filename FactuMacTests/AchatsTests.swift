import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct AchatsTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let autreClient: Client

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
        autreClient = Client()
        autreClient.raisonSociale = "Garage Durand"
        contexte.insert(autreClient)
    }

    private func achat(_ montant: Decimal, _ destination: DestinationAchat, client: Client? = nil) -> Achat {
        let a = Achat(fournisseur: "o2switch", designation: "Hébergement annuel", montant: montant,
                      destination: destination, categorie: .hebergement, client: client)
        a.numeroFacture = "F-123"
        a.auNomDuClient = destination == .debours
        contexte.insert(a)
        return a
    }

    @Test func uneLigneRepritLAchatAuCentime() {
        let a = achat(Decimal(string: "89.90")!, .debours, client: client)
        let f = Creation.facture(pour: client, contexte: contexte)
        let l = f.lignesOrdonnees[0]
        l.reprendre(a)
        #expect(l.type == .debours)
        #expect(l.montant == Decimal(string: "89.90")!)
        #expect(l.fournisseur == "o2switch")
        #expect(l.referenceFournisseur == "F-123")
        #expect(l.justificatifAuNomDuClient)
        #expect(l.designation == "Hébergement annuel")
        #expect(l.achat === a)
    }

    @Test func etatDeRefacturation() throws {
        let interne = achat(20, .interne)
        #expect(interne.etatRefacturation == .sansObjet)

        let a = achat(100, .debours, client: client)
        #expect(a.etatRefacturation == .aRefacturer)
        let f = try #require(RegistreAchats.refacturer([a], contexte: contexte))
        #expect(f.client === client)
        #expect(f.lignes.count == 1)
        #expect(a.etatRefacturation == .enCours)

        let m = MandatDebours(client: client, nature: "Hébergement", plafond: 1000)
        contexte.insert(m)
        f.lignesOrdonnees[0].mandat = m
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: Date())
        #expect(a.etatRefacturation == .refacture)
        #expect(a.facturesEmises.first === f)
    }

    @Test func plusieursAchatsSurUneSeuleFacture() throws {
        let a1 = achat(100, .debours, client: client)
        let a2 = achat(59, .frais, client: client)
        let f = try #require(RegistreAchats.refacturer([a2, a1], contexte: contexte))
        #expect(f.lignes.count == 2)
        #expect(f.totaux.debours == 100)
        #expect(f.totaux.prestations == 59)
    }

    @Test func achatsProposesSurUneLigne() {
        let pourClient = achat(100, .debours, client: client)
        let autre = achat(50, .debours, client: autreClient)
        let frais = achat(30, .frais, client: client)
        _ = achat(10, .interne)
        let f = Creation.facture(pour: client, contexte: contexte)
        let l = f.ajouterLigne(.debours)
        #expect(RegistreAchats.aReprendre(pour: l, client: client, parmi: [pourClient, autre, frais]).map(\.montant) == [100])
        l.type = .frais
        #expect(RegistreAchats.aReprendre(pour: l, client: client, parmi: [pourClient, autre, frais]).map(\.montant) == [30])
    }

    @Test func totauxEtAlertes() {
        let a = achat(100, .debours, client: client)
        let b = achat(40, .interne)
        b.justificatif = Data([1, 2, 3])
        let c = achat(25, .debours, client: client)
        c.auNomDuClient = false
        let t = RegistreAchats.totaux([a, b, c])
        #expect(t.total == 165)
        #expect(t.debours == 125)
        #expect(t.interne == 40)
        #expect(t.aRefacturer == 125)
        #expect(t.sansJustificatif == 2)
        #expect(c.alertes.contains { $0.contains("pas au nom du client") })
        #expect(b.alertes.isEmpty)
    }
}

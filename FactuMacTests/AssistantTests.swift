import Foundation
import SwiftData
import Testing
@testable import FactuMac

/// Parcours pas à pas, de la création à l'encaissement, sur une base de démonstration en mémoire.
@MainActor
struct AssistantTests {
    let conteneur: ModelContainer
    var contexte: ModelContext { conteneur.mainContext }

    init() throws {
        let schema = Schema(SchemaFactuMac.modeles)
        conteneur = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        DonneesDemo.remplir(conteneur.mainContext)
    }

    private func client() throws -> Client {
        try #require(try contexte.fetch(FetchDescriptor<Client>()).first)
    }

    @Test func parcoursFactureJusquAuPaiement() async throws {
        let navigation = Navigation()
        navigation.nouvelleFactureGuidee(contexte: contexte)
        let document = try #require(navigation.assistant?.document)
        #expect(navigation.assistant?.etapeInitiale == 1)
        document.client = try client()
        #expect(document.etapeDeReprise == 2)
        let article = try #require(try contexte.fetch(FetchDescriptor<Article>()).first { $0.type == .prestation })
        document.lignes[0].appliquer(article)
        document.lignes[0].quantite = 2
        document.objet = article.designation
        #expect(document.etapeDeReprise == 4)
        let entreprise = Entreprise.courante(contexte)
        #expect(document.problemes(entreprise) == [])
        try await document.valider(entreprise, contexte: contexte, stripe: nil)
        #expect(document.estTermine)
        #expect(document.numero != nil)
        #expect(document.pdf != nil)
        guard case .facture(let f) = document else { Issue.record("Facture attendue"); return }
        #expect(f.resteDu == article.prixUnitaire * 2)
        try Encaissement.enregistrer(f.resteDu, sur: f, le: Date(), mode: .virement, reference: "", contexte: contexte)
        #expect(f.resteDu == 0)
    }

    @Test func parcoursDevis() async throws {
        let navigation = Navigation()
        navigation.nouveauDevisGuide(pour: try client(), contexte: contexte)
        #expect(navigation.assistant?.etapeInitiale == 2)
        let document = try #require(navigation.assistant?.document)
        document.lignes[0].designation = "Formation"
        document.lignes[0].prixUnitaire = 300
        document.objet = "Formation"
        let entreprise = Entreprise.courante(contexte)
        #expect(document.problemes(entreprise) == [])
        try await document.valider(entreprise, contexte: contexte, stripe: nil)
        #expect(document.estTermine)
        #expect(document.total == 300)
    }

    @Test func unParcoursVideNeLaissePasDeBrouillon() throws {
        let avant = try contexte.fetchCount(FetchDescriptor<Facture>())
        let navigation = Navigation()
        navigation.nouvelleFactureGuidee(contexte: contexte)
        navigation.fermerAssistant(contexte: contexte)
        #expect(navigation.assistant == nil)
        #expect(try contexte.fetchCount(FetchDescriptor<Facture>()) == avant)
        // Dès qu'un client est choisi, le brouillon est gardé.
        navigation.nouvelleFactureGuidee(pour: try client(), contexte: contexte)
        navigation.fermerAssistant(contexte: contexte)
        #expect(try contexte.fetchCount(FetchDescriptor<Facture>()) == avant + 1)
    }

    @Test func unAvoirSeReprendDansLeFormulaireComplet() throws {
        let avoir = Facture(type: .avoir, client: try client())
        contexte.insert(avoir)
        let navigation = Navigation()
        navigation.reprendre(.facture(avoir))
        #expect(navigation.assistant == nil)
        #expect(navigation.factureOuverte === avoir)
    }
}

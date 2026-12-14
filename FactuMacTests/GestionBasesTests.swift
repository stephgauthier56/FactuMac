import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct GestionBasesTests {
    let dossier = FileManager.default.temporaryDirectory.appending(path: "bases-\(UUID().uuidString)")
    let preferences = UserDefaults(suiteName: "tests-\(UUID().uuidString)")!

    @Test func laPremiereOuvertureCreeLaBasePrincipale() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences)
        #expect(g.bases.map(\.nom) == ["Principale"])
        #expect(g.courante.fichier == "default.store")
        #expect(FileManager.default.fileExists(atPath: dossier.appending(path: "FactuMac-bases.json").path))
    }

    @Test func chaqueBaseASesPropresDonnees() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences)
        let c = Client()
        c.raisonSociale = "Client principal"
        g.conteneur.mainContext.insert(c)
        try g.conteneur.mainContext.save()

        let autre = try g.creer(nom: "Association")
        try g.ouvrir(autre)
        #expect(try g.conteneur.mainContext.fetch(FetchDescriptor<Client>()).isEmpty)

        try g.ouvrir(g.bases[0])
        #expect(try g.conteneur.mainContext.fetch(FetchDescriptor<Client>()).map(\.raisonSociale) == ["Client principal"])
    }

    @Test func laBaseOuverteEstMemorisee() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences)
        let autre = try g.creer(nom: "Seconde")
        try g.ouvrir(autre)
        let relance = try GestionBases(dossier: dossier, preferences: preferences)
        #expect(relance.courante.id == autre.id)
        #expect(relance.bases.count == 2)
    }

    @Test func nomsUniquesRenommageEtSuppression() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences)
        #expect(throws: GestionBases.Erreur.self) { try g.creer(nom: "principale") }
        #expect(throws: GestionBases.Erreur.self) { try g.creer(nom: "  ") }
        let b = try g.creer(nom: "Essai")
        try g.renommer(b, en: "Essai 2")
        #expect(g.bases.last?.nom == "Essai 2")
        #expect(throws: GestionBases.Erreur.self) { try g.supprimer(g.courante) }
        let fichier = g.emplacement(b)
        try g.ouvrir(b)
        try g.ouvrir(g.bases[0])
        #expect(FileManager.default.fileExists(atPath: fichier.path))
        try g.supprimer(g.bases[1])
        #expect(g.bases.count == 1)
        #expect(!FileManager.default.fileExists(atPath: fichier.path))
    }

    @Test func laBaseDemoEstRemplie() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, ouvrirDemo: true)
        #expect(g.courante.estDemo)
        #expect(g.courante.nom == "Démo")
        let contexte = g.conteneur.mainContext
        #expect(try contexte.fetch(FetchDescriptor<Article>()).count == 5)
        let factures = try contexte.fetch(FetchDescriptor<Facture>())
        #expect(factures.filter(\.estEmise).count == 3)
        #expect(try contexte.fetch(FetchDescriptor<Paiement>()).count == 2)
        // Une seconde base de démo prend un autre nom.
        try g.creerEtOuvrirDemo()
        #expect(g.courante.nom == "Démo 2")
    }
}

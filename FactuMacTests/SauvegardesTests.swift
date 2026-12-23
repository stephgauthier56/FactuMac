import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct SauvegardesTests {
    let racine = FileManager.default.temporaryDirectory.appending(path: "sauvegardes-\(UUID().uuidString)")
    let preferences = UserDefaults(suiteName: "tests-\(UUID().uuidString)")!

    private func preparer() throws -> (GestionBases, Sauvegardes) {
        let g = try GestionBases(dossier: racine.appending(path: "bases"), preferences: preferences, coffres: [])
        let s = Sauvegardes(bases: g, preferences: preferences, dossierInterne: racine.appending(path: "sauvegardes"))
        return (g, s)
    }

    private func ajouterClient(_ nom: String, _ g: GestionBases) throws {
        let c = Client()
        c.raisonSociale = nom
        g.conteneur.mainContext.insert(c)
        try g.conteneur.mainContext.save()
    }

    @Test func sauvegardeEtRestaurationRetrouventLesDonnees() throws {
        let (g, s) = try preparer()
        try ajouterClient("Client sauvegardé", g)
        let crees = try s.sauvegarderMaintenant()
        #expect(crees.count == 1)
        #expect(s.derniere != nil)
        #expect(s.derniereErreur == nil)

        // Modification après la sauvegarde : elle ne doit pas se retrouver dans la restauration.
        try ajouterClient("Client ajouté après", g)

        let restauree = try s.restaurer(crees[0])
        #expect(restauree.nom.hasPrefix("Principale (restaurée du "))
        #expect(g.bases.count == 2)
        try g.ouvrir(restauree)
        let noms = try g.conteneur.mainContext.fetch(FetchDescriptor<Client>()).map(\.raisonSociale)
        #expect(noms == ["Client sauvegardé"])
    }

    @Test func lesBasesDeDemonstrationNeSontPasSauvegardees() throws {
        let (g, s) = try preparer()
        try g.creerEtOuvrirDemo()
        let crees = try s.sauvegarderMaintenant()
        #expect(crees.count == 1)
        #expect(Sauvegardes.lister(dans: s.dossierInterne).allSatisfy { $0.fiche.nomBase == "Principale" })
    }

    @Test func seulesLesPlusRecentesSontGardees() throws {
        let (_, s) = try preparer()
        s.conserver = 2
        let debut = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<4 {
            try s.sauvegarderMaintenant(date: debut.addingTimeInterval(Double(i) * 86_400))
        }
        let liste = Sauvegardes.lister(dans: s.dossierInterne)
        #expect(liste.count == 2)
        #expect(liste.first?.fiche.date == debut.addingTimeInterval(3 * 86_400))
    }

    @Test func laSauvegardeAutomatiqueSuitLaFrequence() throws {
        let (_, s) = try preparer()
        #expect(s.estDue)
        try s.sauvegarderMaintenant()
        #expect(!s.estDue)
        s.automatique = false
        #expect(!s.estDue)
    }

    @Test func unDossierQuelconqueNEstPasRestaure() throws {
        let (_, s) = try preparer()
        let vide = racine.appending(path: "vide")
        try FileManager.default.createDirectory(at: vide, withIntermediateDirectories: true)
        #expect(throws: Sauvegardes.Erreur.self) { try s.restaurer(vide) }
    }
}

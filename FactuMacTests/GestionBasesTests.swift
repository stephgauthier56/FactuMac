import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import FactuMac

@MainActor
struct GestionBasesTests {
    let dossier = FileManager.default.temporaryDirectory.appending(path: "bases-\(UUID().uuidString)")
    let preferences = UserDefaults(suiteName: "tests-\(UUID().uuidString)")!

    @Test func laPremiereOuvertureCreeLaBasePrincipale() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        #expect(g.bases.map(\.nom) == ["Principale"])
        #expect(g.courante.fichier == "default.store")
        #expect(FileManager.default.fileExists(atPath: dossier.appending(path: "FactuMac-bases.json").path))
    }

    @Test func chaqueBaseASesPropresDonnees() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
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

    @Test func laCouleurDesLibellesEstMemorisee() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        try g.changerCouleur(g.courante, en: "#1E6FD9")
        #expect(g.courante.couleur == "#1E6FD9")
        let relance = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        #expect(relance.courante.couleur == "#1E6FD9")
        try relance.changerCouleur(relance.courante, en: nil)
        #expect(try GestionBases(dossier: dossier, preferences: preferences, coffres: []).courante.couleur == nil)
    }

    @Test func laCouleurFaitLAllerRetourEnHexadecimal() {
        #expect(Color(hex: "#1E6FD9")?.hex == "#1E6FD9")
        #expect(Color(hex: "") == nil)
        #expect(Color(hex: "zzz") == nil)
    }

    @Test func lesObjetsDeLAncienneBaseRestentLisiblesApresLeChangement() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        let e = Entreprise.courante(g.conteneur.mainContext)
        e.nom = "Avant"
        try g.conteneur.mainContext.save()
        let autre = try g.creer(nom: "Autre")
        try g.ouvrir(autre)
        // Une vue de l'ancienne base peut encore lire son objet pendant la reconstruction.
        #expect(e.nom == "Avant")
        try g.ouvrir(g.bases[0])
        #expect(Entreprise.courante(g.conteneur.mainContext).nom == "Avant")
    }

    @Test func laBaseOuverteEstMemorisee() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        let autre = try g.creer(nom: "Seconde")
        try g.ouvrir(autre)
        let relance = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        #expect(relance.courante.id == autre.id)
        #expect(relance.bases.count == 2)
    }

    @Test func nomsUniquesRenommageEtSuppression() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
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
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [], ouvrirDemo: true)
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

    @Test func uneBaseNeuveNEstPasAConvertir() throws {
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        try g.enregistrerCourante()
        #expect(!GestionBases.estAConvertir(g.emplacement(g.courante)))
        #expect(!FileManager.default.fileExists(atPath: dossier.appending(path: "Sauvegardes").path))
    }

    @Test func uneListeIllisibleNePerdPasLesBases() throws {
        do {
            let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
            let autre = try g.creer(nom: "Association")
            try g.ouvrir(autre)
            g.conteneur.mainContext.insert(Client())
            try g.enregistrerCourante()
        }
        try Data("abîmé".utf8).write(to: dossier.appending(path: "FactuMac-bases.json"))
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        #expect(g.bases.map(\.nom) == ["Principale", "Base retrouvée 1"])
        #expect(g.derniereErreur != nil)
        try g.ouvrir(g.bases[1])
        #expect(try g.conteneur.mainContext.fetchCount(FetchDescriptor<Client>()) == 1)
        let fichiers = try FileManager.default.contentsOfDirectory(atPath: dossier.path)
        #expect(fichiers.contains { $0.hasPrefix("FactuMac-bases illisible") })
    }

    @Test func uneBaseIllisibleNEmpechePasDOuvrirLesAutres() throws {
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let abime = Data(repeating: 0x41, count: 8192)
        try abime.write(to: dossier.appending(path: "default.store"))
        #expect(throws: GestionBases.Erreur.self) { try GestionBases(dossier: dossier, preferences: preferences, coffres: []) }

        let bonne = BaseDonnees(id: UUID(), nom: "Bonne", fichier: "Base-bonne.store", dateCreation: Date())
        let abimee = BaseDonnees(id: UUID(), nom: "Abîmée", fichier: "default.store", dateCreation: Date())
        let encodeur = JSONEncoder()
        encodeur.dateEncodingStrategy = .iso8601
        try encodeur.encode([abimee, bonne]).write(to: dossier.appending(path: "FactuMac-bases.json"))
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [])
        #expect(g.courante.nom == "Bonne")
        #expect(g.bases.count == 2)
        #expect(g.derniereErreur?.contains("Abîmée") == true)
        // Le fichier en cause n'est pas touché.
        #expect(try Data(contentsOf: dossier.appending(path: "default.store")) == abime)
    }

    @Test func supprimerUneBaseRetireSesCles() throws {
        let coffre = CoffreMemoire()
        let g = try GestionBases(dossier: dossier, preferences: preferences, coffres: [coffre])
        let b = try g.creer(nom: "Essai")
        try coffre.enregistrer("rk_test_x", base: b.id)
        try coffre.enregistrer("rk_test_y", base: g.courante.id)
        try g.supprimer(b)
        #expect(coffre.lire(base: b.id) == nil)
        #expect(coffre.lire(base: g.courante.id) == "rk_test_y")
    }
}

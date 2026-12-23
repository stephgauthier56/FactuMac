import Foundation
import SwiftData
import Testing
@testable import FactuMac

private final class Repere {}

/// Une base écrite par la 1.0.0 s'ouvre avec la version actuelle, sans perte, et reste utilisable.
@MainActor
struct BaseVersion1Tests {
    let racine = FileManager.default.temporaryDirectory.appending(path: "base1-\(UUID().uuidString)")
    let preferences = UserDefaults(suiteName: "tests-\(UUID().uuidString)")!
    let coffre = CoffreMemoire()
    let sauvegarde: URL
    let releve: String
    let annee = 2026

    init() throws {
        let fichier = try #require(Bundle(for: Repere.self).url(forResource: "Base-1.0.0", withExtension: "data"))
        let contenu = try #require(FileWrapper(serializedRepresentation: Data(contentsOf: fichier)))
        try FileManager.default.createDirectory(at: racine, withIntermediateDirectories: true)
        sauvegarde = racine.appending(path: "FactuMac Principale 1.0.0")
        try contenu.write(to: sauvegarde, originalContentsURL: nil)
        releve = try String(contentsOf: sauvegarde.appending(path: "releve.txt"), encoding: .utf8)
    }

    /// Dossier de l'app tel que la 1.0.0 l'a laissé : le fichier de la base et ses PDF, sans copie de sécurité.
    private func dossierDeLa1() throws -> URL {
        let dossier = racine.appending(path: "Application Support")
        let fm = FileManager.default
        try fm.createDirectory(at: dossier, withIntermediateDirectories: true)
        try fm.copyItem(at: sauvegarde.appending(path: "base.store"), to: dossier.appending(path: "default.store"))
        try fm.copyItem(at: sauvegarde.appending(path: "Pièces"), to: dossier.appending(path: ".default_SUPPORT"))
        return dossier
    }

    private func ouvrir(_ dossier: URL) throws -> GestionBases {
        try GestionBases(dossier: dossier, preferences: preferences, coffres: [coffre])
    }

    @Test func rienNEstPerdu() throws {
        let g = try ouvrir(dossierDeLa1())
        #expect(g.derniereErreur == nil)
        #expect(try ReleveBase.texte(g.conteneur.mainContext, annee: annee) == releve)
    }

    @Test func laBaseConvertieSeRouvreSansRienPerdre() throws {
        let dossier = try dossierDeLa1()
        do {
            let g = try ouvrir(dossier)
            try g.conteneur.mainContext.save()
        }
        #expect(!GestionBases.estAConvertir(dossier.appending(path: "default.store")))
        let relance = try ouvrir(dossier)
        defer { withExtendedLifetime(relance) {} }
        #expect(try ReleveBase.texte(relance.conteneur.mainContext, annee: annee) == releve)
    }

    @Test func lesNouveautesPartentDeValeursNeutres() throws {
        let g = try ouvrir(dossierDeLa1())
        defer { withExtendedLifetime(g) {} } // sans la base ouverte, son contexte n'est plus utilisable
        let contexte = g.conteneur.mainContext
        let entreprise = Entreprise.courante(contexte)
        #expect(entreprise.activite == .liberal)
        #expect(!entreprise.activiteMixte)
        #expect(ReglesRelance(entreprise) == .defaut)
        let factures = try contexte.fetch(FetchDescriptor<Facture>())
        // Les anciennes factures ne partent pas chez Super PDP et n'ont pas de lien de paiement.
        #expect(factures.allSatisfy { $0.transmission == .nonConcernee && $0.lienPaiementURL.isEmpty && $0.relances.isEmpty })
        #expect(try contexte.fetch(FetchDescriptor<FactureRecurrente>()).isEmpty)
        // Tout le chiffre d'affaires d'avant la 1.3 reste en BNC.
        let paiements = try contexte.fetch(FetchDescriptor<Paiement>())
        #expect(paiements.allSatisfy { !$0.ventilation.comporteBIC && $0.ventilation.liberal == $0.recette })
        // Les taux du BIC sont renseignés sur une année créée en 1.0.
        let taux = try #require(try contexte.fetch(FetchDescriptor<ParametresFiscaux>()).first)
        #expect(taux.tauxCotisationsVente == Decimal(string: "12.3"))
        #expect(taux.plafondMicroVente == 203_100)
    }

    @Test func onContinueATravaillerDedans() throws {
        let g = try ouvrir(dossierDeLa1())
        defer { withExtendedLifetime(g) {} } // sans la base ouverte, son contexte n'est plus utilisable
        let contexte = g.conteneur.mainContext
        let entreprise = Entreprise.courante(contexte)
        let date = ISO8601DateFormatter().date(from: "2026-12-28T12:00:00Z")!
        let factures = try contexte.fetch(FetchDescriptor<Facture>())

        // Le brouillon laissé en 1.0 s'émet, au numéro suivant.
        let brouillon = try #require(factures.first { !$0.estEmise })
        try Emission.emettre(brouillon, entreprise: entreprise, contexte: contexte, le: date)
        #expect(brouillon.numero == "F-2026-0005")
        #expect(FacturX.estFacturX(brouillon.pdf))
        #expect(Numerotation.anomalies(factures.compactMap(\.numero)).isEmpty)

        // Une facture de la 1.0 se règle, se corrige et devient récurrente.
        let solde = try #require(factures.first { $0.type == .solde })
        try Encaissement.enregistrer(solde.resteDu, sur: solde, le: date, mode: .virement, contexte: contexte)
        #expect(solde.statutReglement(au: date) == .payee)
        let avoir = Conversion.avoir(depuis: solde, contexte: contexte)
        try Emission.emettre(avoir, entreprise: entreprise, contexte: contexte, le: date)
        #expect(avoir.numero == "F-2026-0006")
        let recurrence = Recurrences.depuis(brouillon, contexte: contexte)
        #expect(!recurrence.lignes.isEmpty)
        try contexte.save()
    }

    @Test func uneCopieEstFaiteAvantLaConversion() throws {
        let dossier = try dossierDeLa1()
        #expect(GestionBases.estAConvertir(dossier.appending(path: "default.store")))
        let g = try ouvrir(dossier)
        let interne = dossier.appending(path: "Sauvegardes")
        let copies = Sauvegardes.lister(dans: interne)
        #expect(copies.count == 1)
        let copie = try #require(copies.first)
        #expect(copie.fiche.avantMiseAJour == true)
        // La copie est encore au format de la 1.0.0, et elle se restaure.
        #expect(GestionBases.estAConvertir(copie.dossier.appending(path: "base.store")))
        let s = Sauvegardes(bases: g, preferences: preferences, dossierInterne: interne)
        try g.ouvrir(s.restaurer(copie.dossier))
        #expect(try ReleveBase.texte(g.conteneur.mainContext, annee: annee) == releve)
        // La rotation des sauvegardes ne l'efface pas.
        s.conserver = 1
        for i in 0..<3 { try s.sauvegarderMaintenant(date: Date().addingTimeInterval(Double(i + 1) * 86_400)) }
        #expect(FileManager.default.fileExists(atPath: copie.dossier.path))
    }

    @Test func uneSauvegardeDeLa1SeRestaure() throws {
        let g = try ouvrir(racine.appending(path: "Neuf"))
        let s = Sauvegardes(bases: g, preferences: preferences, dossierInterne: racine.appending(path: "Sauvegardes"))
        try g.ouvrir(s.restaurer(sauvegarde))
        #expect(try ReleveBase.texte(g.conteneur.mainContext, annee: annee) == releve)
    }
}

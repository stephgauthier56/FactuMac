import Foundation
import SwiftData
import Testing
@testable import FactuMac

/// À exécuter avec le code de la 1.0.0 : fabrique la base d'essai de `BaseVersion1Tests`. Voir LISEZMOI.md.
@MainActor
struct GenerationBase1Tests {
    @Test func fabriquer() throws {
        let fm = FileManager.default
        let racine = fm.temporaryDirectory.appending(path: "base-1.0.0", directoryHint: .isDirectory)
        try? fm.removeItem(at: racine)
        let preferences = UserDefaults(suiteName: "generation-\(UUID().uuidString)")!
        let bases = try GestionBases(dossier: racine.appending(path: "bases"), preferences: preferences)
        let contexte = bases.conteneur.mainContext
        DonneesDemo.remplir(contexte)

        // Ce que les données de démonstration ne couvrent pas.
        let entreprise = Entreprise.courante(contexte)
        entreprise.couleurDocuments = "#1F5C99"
        entreprise.versementLiberatoire = true
        entreprise.logo = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let factures = try contexte.fetch(FetchDescriptor<Facture>())
        let mensuelle = factures.first { $0.numero?.hasSuffix("-0003") == true }!
        let avoir = Conversion.avoir(depuis: mensuelle, contexte: contexte)
        avoir.lignesOrdonnees[0].prixUnitaire = 50
        try Emission.emettre(avoir, entreprise: entreprise, contexte: contexte)
        let errone = try Encaissement.enregistrer(40, sur: mensuelle, le: Date(), mode: .carte, reference: "Erreur", contexte: contexte)
        try Encaissement.annuler(errone, contexte: contexte)
        let brouillon = Conversion.dupliquer(mensuelle, contexte: contexte)
        brouillon.objet = "Brouillon « à finir » ; suite"
        let achat = try contexte.fetch(FetchDescriptor<Achat>()).first { $0.fournisseur == "Logiciel Exemple" }!
        achat.justificatif = mensuelle.pdf
        achat.nomJustificatif = "LX-889.pdf"
        let annee = Calendar.current.component(.year, from: Date())
        _ = ParametresFiscaux.pour(annee, contexte: contexte)
        let declaration = DeclarationURSSAF(periode: "\(annee)-11")
        declaration.caDeclare = 397
        declaration.montantPaye = 111
        declaration.notes = "Payée par prélèvement"
        contexte.insert(declaration)
        try contexte.save()

        let sauvegardes = Sauvegardes(bases: bases, preferences: preferences, dossierInterne: racine.appending(path: "sauvegardes"))
        let copie = try sauvegardes.sauvegarderMaintenant()[0]
        try Data(ReleveBase.texte(contexte, annee: annee).utf8).write(to: copie.appending(path: "releve.txt"))
        let sortie = racine.appending(path: "Base-1.0.0.data")
        try sansIcones(FileWrapper(url: copie)).serializedRepresentation!.write(to: sortie)
        print("BASE-1.0.0 : \(sortie.path)")
    }

    /// Mêmes fichiers, sans les icônes du Finder que macOS joint à chacun (près de 9 Mo en tout).
    private func sansIcones(_ f: FileWrapper) -> FileWrapper {
        let copie = f.isDirectory ? FileWrapper(directoryWithFileWrappers: f.fileWrappers!.mapValues(sansIcones))
                                  : FileWrapper(regularFileWithContents: f.regularFileContents!)
        copie.preferredFilename = f.preferredFilename
        return copie
    }
}

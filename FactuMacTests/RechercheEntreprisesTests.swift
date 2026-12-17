import Foundation
import Testing
@testable import FactuMac

struct RechercheEntreprisesTests {
    /// Extrait simplifié d'une réponse de recherche-entreprises.api.gouv.fr.
    private let json = """
    {
      "results": [
        {
          "siren": "552032534",
          "nom_complet": "DANONE",
          "nom_raison_sociale": "DANONE",
          "activite_principale": "70.10Z",
          "etat_administratif": "A",
          "siege": {
            "siret": "55203253400646",
            "adresse": "17 BOULEVARD HAUSSMANN 75009 PARIS",
            "code_postal": "75009",
            "libelle_commune": "PARIS",
            "activite_principale": "70.10Z",
            "etat_administratif": "A",
            "est_siege": true
          },
          "matching_etablissements": [
            {
              "siret": "55203253400083",
              "adresse": "ROUTE DE LA GARE 69000 LYON",
              "code_postal": "69000",
              "libelle_commune": "LYON",
              "activite_principale": "10.51A",
              "etat_administratif": "F",
              "est_siege": false
            }
          ],
          "champ_inconnu": 42
        }
      ],
      "total_results": 1
    }
    """.data(using: .utf8)!

    @Test func decodeLeSiegeParDefaut() throws {
        let resultats = try RechercheEntreprisesAPI.decoder(json, siretRecherche: nil)
        let danone = try #require(resultats.first)
        #expect(danone.nom == "DANONE")
        #expect(danone.siret == "55203253400646")
        #expect(danone.adresse == "17 BOULEVARD HAUSSMANN")
        #expect(danone.codePostal == "75009")
        #expect(danone.ville == "PARIS")
        #expect(danone.codeNAF == "70.10Z")
        #expect(danone.estSiege)
        #expect(danone.estActive)
        #expect(danone.tvaIntracom == "FR27552032534")
    }

    @Test func retientLEtablissementRecherche() throws {
        let resultats = try RechercheEntreprisesAPI.decoder(json, siretRecherche: "55203253400083")
        let etablissement = try #require(resultats.first)
        #expect(etablissement.siret == "55203253400083")
        #expect(etablissement.ville == "LYON")
        #expect(etablissement.adresse == "ROUTE DE LA GARE")
        #expect(!etablissement.estSiege)
        #expect(!etablissement.estActive)
    }

    @Test func ligneVoieSansCodePostal() {
        #expect(RechercheEntreprisesAPI.ligneVoie("1 RUE X", codePostal: "") == "1 RUE X")
    }

    @Test(arguments: ["55203253400646", "552 032 534 00646", "552-032-534-00646", "552.032.534.00646",
                      "552\u{00A0}032\u{00A0}534\u{00A0}00646", "552\u{202F}032\u{202F}534\u{202F}00646"])
    func unSIRETColleAvecDesSeparateursEstNormalise(_ saisie: String) {
        #expect(RechercheEntreprisesAPI.normaliser(saisie) == "55203253400646")
    }

    @Test func unNomNEstPasModifie() {
        #expect(RechercheEntreprisesAPI.normaliser("LA POSTE 56000") == "LA POSTE 56000")
        #expect(RechercheEntreprisesAPI.normaliser("3-14") == "3-14")
    }

    @Test func requeteVideRefusee() async {
        await #expect(throws: ErreurRecherche.requeteVide) {
            _ = try await RechercheEntreprisesAPI().rechercher("   ")
        }
    }
}

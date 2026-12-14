import Testing
@testable import FactuMac

struct ClientBrouillonTests {
    @Test func unClientSansNomEstInvalide() {
        #expect(!ClientBrouillon().estValide)
    }

    @Test func unSIRETFauxBloqueLEnregistrement() {
        var brouillon = ClientBrouillon()
        brouillon.raisonSociale = "Boulangerie Martin"
        brouillon.siret = "12345678901234"
        #expect(!brouillon.estValide)
        brouillon.siret = "73282932000074"
        #expect(brouillon.estValide)
    }

    @Test func remplirDepuisLAnnuaire() {
        var brouillon = ClientBrouillon()
        brouillon.nomContact = "Mme Martin"
        brouillon.remplir(avec: EntrepriseTrouvee(
            siren: "732829320", siret: "73282932000074", nom: "BOULANGERIE MARTIN",
            adresse: "3 RUE DU FOUR", codePostal: "35000", ville: "RENNES",
            codeNAF: "10.71C", estSiege: true, estActive: true
        ))
        #expect(brouillon.raisonSociale == "BOULANGERIE MARTIN")
        #expect(brouillon.tvaIntracom == "FR44732829320")
        #expect(brouillon.ville == "RENNES")
        #expect(brouillon.nomContact == "Mme Martin")
    }
}

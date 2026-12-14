import Testing
@testable import FactuMac

struct IdentifiantsEntrepriseTests {
    @Test func sirenValide() {
        #expect(IdentifiantsEntreprise.estSIRENValide("552032534"))
        #expect(IdentifiantsEntreprise.estSIRENValide("552 032 534"))
    }

    @Test func sirenInvalide() {
        #expect(!IdentifiantsEntreprise.estSIRENValide("552032535"))
        #expect(!IdentifiantsEntreprise.estSIRENValide("55203253"))
    }

    @Test func siretValide() {
        #expect(IdentifiantsEntreprise.estSIRETValide("55203253400646"))
        #expect(IdentifiantsEntreprise.estSIRETValide("552 032 534 00646"))
        #expect(IdentifiantsEntreprise.estSIRETValide("73282932000074"))
    }

    @Test func siretInvalide() {
        #expect(!IdentifiantsEntreprise.estSIRETValide("55203253400647"))
        #expect(!IdentifiantsEntreprise.estSIRETValide("552032534"))
        #expect(!IdentifiantsEntreprise.estSIRETValide(""))
    }

    @Test func siretLaPoste() {
        // Les établissements de La Poste suivent une règle propre (somme des chiffres multiple de 5).
        #expect(IdentifiantsEntreprise.estSIRETValide("35600000000015"))
        #expect(!IdentifiantsEntreprise.estSIRETValide("35600000012345"))
    }

    @Test func numeroTVA() {
        #expect(IdentifiantsEntreprise.numeroTVA(siren: "552032534") == "FR27552032534")
        #expect(IdentifiantsEntreprise.numeroTVA(siren: "732829320") == "FR44732829320")
        #expect(IdentifiantsEntreprise.numeroTVA(siren: "123") == nil)
    }

    @Test func formatageSIRET() {
        #expect(IdentifiantsEntreprise.formaterSIRET("55203253400646") == "552 032 534 00646")
        #expect(IdentifiantsEntreprise.formaterSIRET("abc") == "abc")
    }
}

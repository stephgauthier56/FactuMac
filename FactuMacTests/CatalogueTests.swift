import Foundation
import Testing
@testable import FactuMac

struct CatalogueTests {
    let articles = [
        Article(reference: "SITE-VIT", designation: "Création d'un site vitrine", type: .prestation, unite: "forfait", prixUnitaire: 1200),
        Article(reference: "RS-MOIS", designation: "Gestion des réseaux sociaux", type: .prestation, unite: "mois", prixUnitaire: 350),
        Article(reference: "NDD", designation: "Nom de domaine (1 an)", type: .frais, unite: "an", prixUnitaire: 12),
    ]

    @Test func laReferenceEstUniqueSansTenirCompteDeLaCasse() {
        #expect(Catalogue.probleme(reference: " ndd ", designation: "Autre", pour: nil, parmi: articles) == "La référence NDD existe déjà.")
        #expect(Catalogue.probleme(reference: "NDD", designation: "Nom", pour: articles[2], parmi: articles) == nil)
        #expect(Catalogue.probleme(reference: "", designation: "X", pour: nil, parmi: articles) != nil)
        #expect(Catalogue.probleme(reference: "NEW", designation: " ", pour: nil, parmi: articles) != nil)
    }

    @Test func referenceSuivante() {
        let liste = articles + [Article(reference: "PRE-001"), Article(reference: "PRE-002")]
        #expect(Catalogue.referenceSuivante(.prestation, parmi: liste) == "PRE-003")
        #expect(Catalogue.referenceSuivante(.debours, parmi: liste) == "DEB-001")
    }

    @Test func suggestionsParReferenceOuDesignation() {
        #expect(Catalogue.suggestions("site", parmi: articles).map(\.reference) == ["SITE-VIT"])
        #expect(Catalogue.suggestions("réseaux", parmi: articles).map(\.reference) == ["RS-MOIS"])
        #expect(Catalogue.suggestions("", parmi: articles).isEmpty)
        articles[1].archive = true
        #expect(Catalogue.suggestions("réseaux", parmi: articles).isEmpty)
        articles[1].archive = false
    }

    @Test func laReferenceExacteVientEnPremier() {
        let liste = [Article(reference: "NDD-PRO", designation: "Nom de domaine pro"), articles[2]]
        #expect(Catalogue.suggestions("ndd", parmi: liste).first?.reference == "NDD")
        #expect(Catalogue.exact("ndd", parmi: liste)?.reference == "NDD")
        #expect(Catalogue.exact("création d'un site vitrine", parmi: articles)?.reference == "SITE-VIT")
        #expect(Catalogue.exact("création", parmi: articles) == nil)
    }

    @Test func appliquerUnArticleRemplitLaLigne() {
        let l = Ligne()
        l.appliquer(articles[2])
        #expect(l.referenceArticle == "NDD")
        #expect(l.type == .frais)
        #expect(l.unite == "an")
        #expect(l.montant == 12)
        // La référence est reprise sur le PDF et conservée en copie.
        #expect(l.copie().referenceArticle == "NDD")
    }
}

import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct FacturXTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let date = ISO8601DateFormatter().date(from: "2026-12-14T10:00:00Z")!

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Stéphane Exemple"
        entreprise.nomCommercial = "Studio Exemple"
        entreprise.siret = "73282932000074"
        entreprise.adresse = "1 rue de la Paix"
        entreprise.codePostal = "75002"
        entreprise.ville = "Paris"
        entreprise.email = "contact@exemple.fr"
        entreprise.iban = "FR76 3000 6000 0112 3456 7890 189"
        entreprise.bic = "AGRIFRPP"
        contexte.insert(entreprise)
        client = Client()
        client.raisonSociale = "Boulangerie Martin & Fils"
        client.nomContact = "Julie Martin"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        client.email = "julie@boulangerie.fr"
        contexte.insert(client)
    }

    private func facture() -> Facture {
        let f = Facture(client: client)
        contexte.insert(f)
        f.objet = "Site vitrine"
        f.debutPrestation = date
        let a = f.ajouterLigne(.prestation)
        a.designation = "Création du site"
        a.prixUnitaire = 1200
        a.remise = 100
        let b = f.ajouterLigne(.prestation)
        b.designation = "Formation"
        b.quantite = Decimal(string: "1.5")!
        b.unite = "h"
        b.prixUnitaire = 60
        return f
    }

    private func document(_ f: Facture) throws -> XMLDocument {
        let xml = try #require(FacturX.xml(dans: f.pdf))
        return try XMLDocument(data: xml)
    }

    private func valeur(_ doc: XMLDocument, _ chemin: String) throws -> String? {
        try doc.nodes(forXPath: chemin).first?.stringValue
    }

    /// Garde une copie des fichiers produits, pour les vérifier avec un validateur externe.
    private func archiver(_ f: Facture, _ nom: String) {
        let dossier = FileManager.default.temporaryDirectory.appending(path: "FacturX-essais", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        try? f.pdf?.write(to: dossier.appending(path: "\(nom).pdf"))
        print("Factur-X d'essai : \(dossier.appending(path: "\(nom).pdf").path)")
    }

    @Test func uneFactureEmiseEstUnFacturX() throws {
        let f = facture()
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: date)
        archiver(f, "facture")
        #expect(FacturX.estFacturX(f.pdf))
        let pdf = try #require(f.pdf)
        #expect(pdf.range(of: Data("<pdfaid:part>3</pdfaid:part>".utf8)) != nil)
        #expect(pdf.range(of: Data("/AFRelationship /Alternative".utf8)) != nil)

        let doc = try document(f)
        #expect(try valeur(doc, "//*[local-name()='ExchangedDocument']/*[local-name()='ID']") == "F-2026-0001")
        #expect(try valeur(doc, "//*[local-name()='ExchangedDocument']/*[local-name()='TypeCode']") == "380")
        #expect(try valeur(doc, "//*[local-name()='GuidelineSpecifiedDocumentContextParameter']/*[local-name()='ID']") == "urn:cen.eu:en16931:2017")
        // 1 100 € + 1,5 h × 60 € = 1 190 €
        #expect(try valeur(doc, "//*[local-name()='DuePayableAmount']") == "1190.00")
        #expect(try valeur(doc, "//*[local-name()='BilledQuantity'][@unitCode='HUR']") == "1.5")
        #expect(try valeur(doc, "//*[local-name()='ApplicableHeaderTradeSettlement']/*[local-name()='ApplicableTradeTax']/*[local-name()='ExemptionReasonCode']") == "VATEX-FR-FRANCHISE")
        #expect(try valeur(doc, "//*[local-name()='SellerTradeParty']//*[local-name()='SpecifiedTaxRegistration']/*[local-name()='ID'][@schemeID='FC']") == "732829320")
        #expect(try valeur(doc, "//*[local-name()='BuyerTradeParty']/*[local-name()='Name']") == "Boulangerie Martin & Fils")
        #expect(try valeur(doc, "//*[local-name()='BuyerTradeParty']//*[local-name()='PostcodeCode']") == "56000")
        #expect(try valeur(doc, "//*[local-name()='IBANID']") == "FR7630006000011234567890189")
        let sujets = try doc.nodes(forXPath: "//*[local-name()='IncludedNote']/*[local-name()='SubjectCode']").compactMap(\.stringValue)
        for code in ["PMT", "PMD", "AAB", "TXD"] { #expect(sujets.filter { $0 == code }.count == 1) }
    }

    @Test func acompteSoldeEtAvoir() throws {
        let devis = Devis(client: client)
        contexte.insert(devis)
        devis.pourcentageAcompte = 30
        let l = devis.ajouterLigne(.prestation)
        l.designation = "Site vitrine"
        l.prixUnitaire = 1000
        try Emission.finaliser(devis, entreprise: entreprise, contexte: contexte, le: date)
        devis.statut = .accepte

        let acompte = Conversion.acompte(depuis: devis, entreprise: entreprise, contexte: contexte)
        try Emission.emettre(acompte, entreprise: entreprise, contexte: contexte, le: date)
        archiver(acompte, "acompte")
        #expect(try valeur(document(acompte), "//*[local-name()='ExchangedDocument']/*[local-name()='TypeCode']") == "386")

        let solde = Conversion.solde(depuis: devis, entreprise: entreprise, contexte: contexte)
        try Emission.emettre(solde, entreprise: entreprise, contexte: contexte, le: date)
        archiver(solde, "solde")
        let s = try document(solde)
        #expect(try valeur(s, "//*[local-name()='TotalPrepaidAmount']") == "300.00")
        #expect(try valeur(s, "//*[local-name()='DuePayableAmount']") == "700.00")
        #expect(try valeur(s, "//*[local-name()='InvoiceReferencedDocument']/*[local-name()='IssuerAssignedID']") == acompte.numero)
        #expect(try valeur(s, "//*[local-name()='ContractReferencedDocument']/*[local-name()='IssuerAssignedID']") == devis.numero)

        let avoir = Conversion.avoir(depuis: solde, contexte: contexte)
        try Emission.emettre(avoir, entreprise: entreprise, contexte: contexte, le: date)
        archiver(avoir, "avoir")
        let a = try document(avoir)
        #expect(try valeur(a, "//*[local-name()='ExchangedDocument']/*[local-name()='TypeCode']") == "381")
        #expect(try valeur(a, "//*[local-name()='InvoiceReferencedDocument']/*[local-name()='IssuerAssignedID']") == solde.numero)
    }

    @Test func clientParticulierALEtranger() throws {
        client.type = .particulier
        client.raisonSociale = ""
        client.siret = ""
        client.pays = "Belgique"
        client.codePostal = "1000"
        client.ville = "Bruxelles"
        let f = facture()
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: date)
        archiver(f, "particulier")
        let doc = try document(f)
        #expect(try valeur(doc, "//*[local-name()='BuyerTradeParty']//*[local-name()='CountryID']") == "BE")
        #expect(try doc.nodes(forXPath: "//*[local-name()='BuyerTradeParty']/*[local-name()='SpecifiedLegalOrganization']").isEmpty)
    }

    @Test func uneAncienneFacturePeutEtreConvertie() throws {
        let f = facture()
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: date)
        // Simule une facture émise avant Factur-X : PDF simple, coordonnées sans adresse détaillée.
        f.pdf = RenduPDF.pdf(ContenuDocument(facture: f, entreprise: entreprise))
        var ancien = try #require(Coordonnees.decode(f.clientFige))
        ancien.postale = nil
        f.clientFige = ancien.encode()
        #expect(!FacturX.estFacturX(f.pdf))
        try ConversionFacturX.convertir(f, entreprise: entreprise, contexte: contexte)
        #expect(FacturX.estFacturX(f.pdf))
        let doc = try document(f)
        #expect(try valeur(doc, "//*[local-name()='BuyerTradeParty']//*[local-name()='CityName']") == "Vannes")
        #expect(try valeur(doc, "//*[local-name()='BuyerTradeParty']//*[local-name()='LineOne']") == "2 place du Marché")
    }

    @Test func codesPaysEtUnites() {
        #expect(AdressePostale(pays: "France").codePays == "FR")
        #expect(AdressePostale(pays: "belgique").codePays == "BE")
        #expect(AdressePostale(pays: "Suisse").codePays == "CH")
        #expect(FacturXML.codeUnite("Jours") == "DAY")
        #expect(FacturXML.codeUnite("") == "C62")
        #expect(FacturXML.montant(Decimal(string: "12.5")!) == "12.50")
        #expect(PDFA3.chaine("Facture") == "(Facture)")
        #expect(PDFA3.chaine("é") == "<FEFF00E9>")
        #expect(PDFA3.nomPDF("text/xml") == "text#2Fxml")
    }
}

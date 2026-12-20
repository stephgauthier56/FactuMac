import Foundation
import SwiftData
import Testing
@testable import FactuMac

/// Faux Stripe : enregistre les appels et rend des réponses préparées.
final class FauxStripe: ServiceStripe, @unchecked Sendable {
    struct Creation: Equatable { var centimes: Int; var libelle: String; var metadonnees: [String: String] }
    struct Modification: Equatable { var id: String; var actif: Bool?; var metadonnees: [String: String] }

    var creations: [Creation] = []
    var modifications: [Modification] = []
    var recus: [String: [PaiementStripe]] = [:]
    var erreurCreation: Error?
    var erreurLecture: Error?
    private var compteur = 0

    func verifier(cle: String) async throws {}

    func creerLien(cle: String, centimes: Int, libelle: String, metadonnees: [String: String]) async throws -> LienStripe {
        if let erreurCreation { throw erreurCreation }
        creations.append(Creation(centimes: centimes, libelle: libelle, metadonnees: metadonnees))
        compteur += 1
        return LienStripe(id: "plink_\(compteur)", url: "https://buy.stripe.com/test_\(compteur)", estTest: true)
    }

    func modifierLien(cle: String, id: String, actif: Bool?, metadonnees: [String: String]) async throws {
        modifications.append(Modification(id: id, actif: actif, metadonnees: metadonnees))
    }

    func paiements(cle: String, lien id: String) async throws -> [PaiementStripe] {
        if let erreurLecture { throw erreurLecture }
        return recus[id] ?? []
    }
}

/// En série : l'émission avec lien et le pointage ne se chevauchent jamais dans l'app.
@MainActor
@Suite(.serialized)
struct PaiementEnLigneTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let stripe = FauxStripe()
    let config = ConfigurationStripe(cle: "rk_test_1234567890abcdef", estTest: true)

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Stéphane Exemple"
        entreprise.siret = "73282932000074"
        entreprise.adresse = "1 rue de la Paix"
        entreprise.codePostal = "56000"
        entreprise.ville = "Vannes"
        contexte.insert(entreprise)
        client = Client()
        client.raisonSociale = "Boulangerie Martin"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        contexte.insert(client)
    }

    private func brouillon(_ montant: Decimal, objet: String = "Site vitrine") -> Facture {
        let f = Facture(client: client)
        contexte.insert(f)
        f.objet = objet
        let l = f.ajouterLigne(.prestation)
        l.designation = "Site"
        l.prixUnitaire = montant
        return f
    }

    private func emise(_ montant: Decimal) async throws -> Facture {
        let f = brouillon(montant)
        try await PaiementEnLigne.emettre(f, entreprise: entreprise, contexte: contexte, configuration: config, service: stripe)
        return f
    }

    // MARK: Émission

    @Test func lEmissionCreeUnLienImprimeSurLaFacture() async throws {
        let f = try await emise(800)
        #expect(f.estEmise)
        #expect(stripe.creations == [.init(centimes: 80000, libelle: "Facture \(f.numero!) – Site vitrine",
                                           metadonnees: ["factumac_numero": f.numero!])])
        #expect(f.lienPaiementID == "plink_1")
        #expect(f.lienPaiementActif && f.lienPaiementTest)
        #expect(f.lienPaiementMontant == 800)
        let contenu = ContenuDocument(facture: f, entreprise: entreprise)
        #expect(contenu.lienPaiement == "https://buy.stripe.com/test_1")
        #expect(contenu.lienPaiementTest)
        #expect(EnvoiCourriel.phraseCarte(f).contains("https://buy.stripe.com/test_1"))
    }

    @Test func sansCleOuSansCarteLaFactureEstEmiseSansLien() async throws {
        let f = brouillon(500)
        try await PaiementEnLigne.emettre(f, entreprise: entreprise, contexte: contexte, configuration: nil, service: stripe)
        #expect(f.estEmise && f.lienPaiementURL.isEmpty)

        let g = brouillon(500)
        g.proposerPaiementCarte = false
        try await PaiementEnLigne.emettre(g, entreprise: entreprise, contexte: contexte, configuration: config, service: stripe)
        #expect(g.estEmise && g.lienPaiementURL.isEmpty)
        #expect(stripe.creations.isEmpty)
        #expect(ContenuDocument(facture: g, entreprise: entreprise).lienPaiement.isEmpty)
    }

    @Test func uneFactureIncompleteNeCreeAucunLien() async throws {
        let f = brouillon(500)
        f.lignes.first?.designation = ""
        await #expect(throws: ErreurEmission.self) {
            try await PaiementEnLigne.emettre(f, entreprise: entreprise, contexte: contexte, configuration: config, service: stripe)
        }
        #expect(stripe.creations.isEmpty)
        #expect(!f.estEmise)
    }

    @Test func stripeInjoignableNEmpechePasLEmission() async throws {
        stripe.erreurCreation = URLError(.notConnectedToInternet)
        let f = brouillon(300)
        let avertissement = try await PaiementEnLigne.emettre(f, entreprise: entreprise, contexte: contexte,
                                                             configuration: config, service: stripe)
        #expect(f.estEmise)
        #expect(f.lienPaiementURL.isEmpty)
        #expect(avertissement != nil)
    }

    @Test func leNumeroPrevuEstCeluiAttribue() throws {
        let prevu = try Numerotation.prochain(Numerotation.prefixeFacture, date: Date(), contexte: contexte)
        let f = brouillon(100)
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte)
        #expect(f.numero == prevu)
        #expect(try Numerotation.prochain(Numerotation.prefixeFacture, date: Date(), contexte: contexte) != prevu)
    }

    // MARK: Pointage

    @Test func unPaiementParCarteEstPointeUneSeuleFois() async throws {
        let f = try await emise(800)
        let jour = Date(timeIntervalSince1970: 1_797_000_000)
        stripe.recus["plink_1"] = [PaiementStripe(sessionID: "cs_test_A", centimes: 80000, date: jour)]

        let r = await PaiementEnLigne.synchroniser(contexte: contexte, configuration: config, service: stripe)
        #expect(r.encaissements.count == 1)
        #expect(r.avertissements.isEmpty)
        #expect(f.resteDu == 0)
        let p = try #require(f.paiements.first)
        #expect(p.mode == .carte && p.date == jour && p.reference == "Stripe cs_test_A")
        // Facture réglée : le lien est désactivé.
        #expect(!f.lienPaiementActif)
        #expect(stripe.modifications.last == .init(id: "plink_1", actif: false, metadonnees: [:]))

        // Nouvelle vérification : rien de plus.
        f.lienPaiementActif = true
        let r2 = await PaiementEnLigne.synchroniser(contexte: contexte, configuration: config, service: stripe)
        #expect(r2.encaissements.isEmpty)
        #expect(f.paiements.count == 1)
    }

    @Test func unPaiementEnTropEstSignaleSansEtreEnregistre() async throws {
        let f = try await emise(800)
        try Encaissement.enregistrer(300, sur: f, le: Date(), mode: .virement, contexte: contexte)
        stripe.recus["plink_1"] = [PaiementStripe(sessionID: "cs_test_B", centimes: 80000, date: Date())]
        let r = await PaiementEnLigne.synchroniser(contexte: contexte, configuration: config, service: stripe)
        #expect(r.encaissements.isEmpty)
        #expect(r.avertissements.count == 1)
        #expect(f.resteDu == 500)
        #expect(!f.lienPaiementActif)
    }

    @Test func unPaiementPartielALaMainDesactiveLeLien() async throws {
        let f = try await emise(800)
        try Encaissement.enregistrer(200, sur: f, le: Date(), mode: .wero, contexte: contexte)
        _ = await PaiementEnLigne.synchroniser([f], contexte: contexte, configuration: config, service: stripe)
        #expect(!f.lienPaiementActif)
        // Un nouveau lien demande le reste dû.
        try await PaiementEnLigne.creerLien(f, contexte: contexte, configuration: config, service: stripe)
        #expect(stripe.creations.last?.centimes == 60000)
        #expect(f.lienPaiementActif && f.lienPaiementMontant == 600)
    }

    @Test func unAvoirDesactiveLeLienDeLaFactureCorrigee() async throws {
        let f = try await emise(800)
        let a = Conversion.avoir(depuis: f, contexte: contexte)
        try await PaiementEnLigne.emettre(a, entreprise: entreprise, contexte: contexte, configuration: config, service: stripe)
        #expect(a.estEmise && a.lienPaiementURL.isEmpty)
        #expect(!f.lienPaiementActif)
    }

    @Test func pasDeReseauPasDAlerte() async throws {
        _ = try await emise(800)
        stripe.erreurLecture = URLError(.notConnectedToInternet)
        let r = await PaiementEnLigne.synchroniser(contexte: contexte, configuration: config, service: stripe)
        #expect(r.avertissements.isEmpty)
    }

    @Test func unLienDeTestNEstPasLuAvecUneCleReelle() async throws {
        let f = try await emise(800)
        stripe.recus["plink_1"] = [PaiementStripe(sessionID: "cs_test_C", centimes: 80000, date: Date())]
        let reelle = ConfigurationStripe(cle: "rk_live_1234567890abcdef", estTest: false)
        _ = await PaiementEnLigne.synchroniser(contexte: contexte, configuration: reelle, service: stripe)
        #expect(f.paiements.isEmpty)
    }

    // MARK: Clé et API

    @Test func controleDesCles() throws {
        #expect(ClientStripe.estCleTest("rk_test_51Abcdefghij") == true)
        #expect(ClientStripe.estCleTest(" sk_live_51Abcdefghij\n") == false)
        #expect(ClientStripe.estCleTest("pk_test_51Abcdefghij") == nil)
        #expect(ClientStripe.estCleTest("rk_test_") == nil)
        #expect(throws: ErreurStripe.cleReelleDansDemo) { try ConfigurationStripe.valider("rk_live_51Abcdefghij", demo: true) }
        let c = try ConfigurationStripe.valider("rk_test_51Abcdefghij", demo: true)
        #expect(c.estTest && c.apercu == "rk_test_…ghij")
        let coffre = CoffreMemoire()
        let base = BaseDonnees(id: UUID(), nom: "Démo", fichier: "x", dateCreation: Date(), estDemo: true)
        #expect(ConfigurationStripe.pour(base, coffre: coffre) == nil)
        try coffre.enregistrer("rk_test_51Abcdefghij", base: base.id)
        #expect(ConfigurationStripe.pour(base, coffre: coffre)?.estTest == true)
    }

    @Test func parametresDeCreationDuLien() {
        let p = ClientStripe.parametresCreation(centimes: 12345, libelle: "Facture F-2026-0001", metadonnees: ["factumac_numero": "F-2026-0001"])
        let d = Dictionary(p, uniquingKeysWith: { a, _ in a })
        #expect(d["line_items[0][price_data][unit_amount]"] == "12345")
        #expect(d["line_items[0][price_data][currency]"] == "eur")
        #expect(d["restrictions[completed_sessions][limit]"] == "1")
        #expect(d["payment_method_types[0]"] == "card")
        #expect(d["metadata[factumac_numero]"] == "F-2026-0001")
        #expect(ClientStripe.encoder([("a[b]", "É & c")]) == "a%5Bb%5D=%C3%89%20%26%20c")
        #expect(PaiementEnLigne.centimes(Decimal(string: "1234.565")!) == 123457)
    }

    @Test func lectureDesSessionsPayees() throws {
        let json = """
        {"object":"list","has_more":false,"data":[
          {"id":"cs_1","amount_total":80000,"created":1797000000,"payment_status":"paid","currency":"eur"},
          {"id":"cs_2","amount_total":80000,"created":1797000001,"payment_status":"unpaid","currency":"eur"},
          {"id":"cs_3","amount_total":5000,"created":1797000002,"payment_status":"paid","currency":"usd"}
        ]}
        """
        let p = try ClientStripe.decoderSessions(Data(json.utf8))
        #expect(p == [PaiementStripe(sessionID: "cs_1", centimes: 80000, date: Date(timeIntervalSince1970: 1_797_000_000))])
        let e = ClientStripe.erreur(code: 403, donnees: Data(#"{"error":{"message":"rak_ missing checkout_session_read"}}"#.utf8))
        #expect(e == .droitManquant("rak_ missing checkout_session_read"))
        #expect(ClientStripe.erreur(code: 401, donnees: Data()) == .cleRefusee)
    }
}

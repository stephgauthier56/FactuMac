import Foundation
import SwiftData
import Testing
@testable import FactuMac

/// Faux Super PDP : enregistre les appels et rend des réponses préparées.
final class FauxSuperPDP: ServiceSuperPDP, @unchecked Sendable {
    struct Declaration: Equatable { var facture: Int; var montant: Decimal }

    var depots: [String] = []
    var encaissements: [Declaration] = []
    var evenementsPrets: [EvenementSuperPDP] = []
    var recues: [FactureRecue] = []
    var annuaireReponse: [EntreeAnnuaire] = []
    var refusDepot: String?
    var dejaDeposees: [String: Int] = [:]
    var entrepriseReponse = EntrepriseSuperPDP(id: 1, nom: "Burger Queen", numero: "000000002", estBacASable: true)
    var lectures = 0
    private var compteur = 100

    func entreprise(_ id: IdentifiantsSuperPDP) async throws -> EntrepriseSuperPDP { entrepriseReponse }
    func annuaire(_ id: IdentifiantsSuperPDP, siren: String) async throws -> [EntreeAnnuaire] { annuaireReponse }

    func deposer(_ id: IdentifiantsSuperPDP, pdf: Data, reference: String) async throws -> (Int, [EvenementSuperPDP]) {
        if let refusDepot { throw ErreurSuperPDP.reponse(400, refusDepot) }
        depots.append(reference)
        compteur += 1
        return (compteur, [EvenementSuperPDP(id: compteur * 10, factureID: compteur, code: "api:uploaded", texte: "", date: Date())])
    }

    func chercherEmise(_ id: IdentifiantsSuperPDP, reference: String) async throws -> Int? { dejaDeposees[reference] }

    func evenements(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<EvenementSuperPDP> {
        lectures += 1
        return PageSuperPDP(elements: evenementsPrets.filter { $0.id > apres }, suite: false)
    }

    func declarerEncaissement(_ id: IdentifiantsSuperPDP, facture: Int, montant: Decimal, date: Date) async throws {
        encaissements.append(Declaration(facture: facture, montant: montant))
    }

    func facturesRecues(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<FactureRecue> {
        PageSuperPDP(elements: recues.filter { $0.id > apres }, suite: false)
    }

    func pdf(_ id: IdentifiantsSuperPDP, facture: Int) async throws -> Data { Data("%PDF-1.7 \(facture)".utf8) }
}

@MainActor
@Suite(.serialized)
struct TransmissionTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let service = FauxSuperPDP()
    let id = IdentifiantsSuperPDP(clientID: "client-essai", secret: "secret-essai")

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

    private func emise(_ montant: Decimal, client c: Client? = nil) throws -> Facture {
        let f = Facture(client: c ?? client)
        contexte.insert(f)
        f.objet = "Site vitrine"
        let l = f.ajouterLigne(.prestation)
        l.designation = "Site"
        l.prixUnitaire = montant
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte)
        return f
    }

    private func synchroniser(_ curseurs: Transmission.Curseurs = .init()) async throws -> Transmission.Rapport {
        let factures = try contexte.fetch(FetchDescriptor<Facture>())
        let achats = try contexte.fetch(FetchDescriptor<Achat>())
        return await Transmission.synchroniser(factures: factures, achats: achats, contexte: contexte,
                                               identifiants: id, service: service, curseurs: curseurs)
    }

    // MARK: File d'envoi

    @Test func seulesLesFacturesAuxEntreprisesFrancaisesSontConcernees() throws {
        let pro = try emise(800)
        #expect(Transmission.concernee(pro))

        let particulier = Client()
        particulier.type = .particulier
        particulier.nomContact = "Jean Dupont"
        particulier.adresse = "3 rue Haute"
        particulier.codePostal = "56000"
        particulier.ville = "Vannes"
        contexte.insert(particulier)
        #expect(!Transmission.concernee(try emise(100, client: particulier)))

        let brouillon = Facture(client: client)
        contexte.insert(brouillon)
        #expect(!Transmission.concernee(brouillon))
    }

    @Test func uneFactureEmiseEstDeposeeEtSuivie() async throws {
        let f = try emise(800)
        Transmission.mettreEnFile(f)
        #expect(f.transmission == .aTransmettre)

        let r = try await synchroniser()
        #expect(service.depots == [f.numero!])
        #expect(r.deposees == 1)
        #expect(f.transmission == .deposee)
        #expect(f.transmissionID == 101)

        service.evenementsPrets = [
            EvenementSuperPDP(id: 2000, factureID: 101, code: "fr:200", texte: "", date: Date()),
            EvenementSuperPDP(id: 2001, factureID: 101, code: "ppf:flow-1", texte: "", date: Date()),
            EvenementSuperPDP(id: 2002, factureID: 101, code: "fr:202", texte: "", date: Date()),
            EvenementSuperPDP(id: 2003, factureID: 999, code: "fr:210", texte: "Pas pour nous", date: Date()),
        ]
        let r2 = try await synchroniser(r.curseurs)
        #expect(f.transmissionStatut == "fr:202")
        #expect(Transmission.libelle(f.transmissionStatut) == "Reçue par la plateforme du client")
        #expect(r2.curseurs.evenements == 2003)
        #expect(r2.avertissements.isEmpty)
        // Une seconde synchronisation ne redépose rien.
        #expect(service.depots.count == 1)
    }

    @Test func unRefusAuDepotEstSignale() async throws {
        let f = try emise(800)
        Transmission.mettreEnFile(f)
        service.refusDepot = "Adresse du destinataire inconnue"
        let r = try await synchroniser()
        #expect(f.transmission == .rejetee)
        #expect(f.transmissionMessage == "Adresse du destinataire inconnue")
        #expect(r.rejetees == 1)
        #expect(r.avertissements.count == 1)

        // Renvoi après correction : la facture repart.
        service.refusDepot = nil
        Transmission.mettreEnFile(f)
        _ = try await synchroniser()
        #expect(f.transmission == .deposee)
    }

    @Test func unDepotDontLaReponseSEstPerdueNEstPasDouble() async throws {
        let f = try emise(800)
        Transmission.mettreEnFile(f)
        service.refusDepot = "Fichier déjà chargé"
        service.dejaDeposees[f.numero!] = 555
        _ = try await synchroniser()
        #expect(f.transmission == .deposee)
        #expect(f.transmissionID == 555)
    }

    @Test func unRejetOuUnRefusDuClientDonneUnAvertissement() async throws {
        let f = try emise(800)
        let g = try emise(400)
        Transmission.mettreEnFile(f)
        Transmission.mettreEnFile(g)
        _ = try await synchroniser()
        service.evenementsPrets = [
            EvenementSuperPDP(id: 3000, factureID: f.transmissionID, code: "fr:213", texte: "BR-FR-12", date: Date()),
            EvenementSuperPDP(id: 3001, factureID: g.transmissionID, code: "fr:210", texte: "Prix erroné", date: Date()),
        ]
        let r = try await synchroniser()
        #expect(f.transmission == .rejetee)
        #expect(g.transmission == .deposee && g.transmissionStatut == "fr:210")
        #expect(r.avertissements.count == 2)
    }

    // MARK: Encaissements

    @Test func lesEncaissementsSontDeclaresUneSeuleFois() async throws {
        let f = try emise(800)
        Transmission.mettreEnFile(f)
        _ = try await synchroniser()
        try Encaissement.enregistrer(300, sur: f, le: Date(), mode: .virement, contexte: contexte)
        _ = try await synchroniser()
        #expect(service.encaissements == [.init(facture: f.transmissionID, montant: 300)])
        try Encaissement.enregistrer(500, sur: f, le: Date(), mode: .carte, contexte: contexte)
        _ = try await synchroniser()
        _ = try await synchroniser()
        #expect(service.encaissements.map(\.montant) == [300, 500])
        #expect(f.encaissementDeclare == 800)

        // « Encaissée » ne remplace pas le statut donné par le client.
        f.transmissionStatut = "fr:205"
        Transmission.appliquer(EvenementSuperPDP(id: 1, factureID: f.transmissionID, code: "fr:212", texte: "", date: Date()), a: f)
        #expect(f.transmissionStatut == "fr:205")
    }

    @Test func leCorpsEncaisseeSuitLaNorme() throws {
        let date = try #require(ClientSuperPDP.date("2026-12-20"))
        let corps = ClientSuperPDP.corpsEncaissement(facture: 42, montant: Decimal(string: "123.4")!, date: date)
        #expect(corps["status_code"] as? String == "fr:212")
        let details = try #require(corps["details"] as? [[String: Any]])
        let donnees = try #require(details.first?["reported_data"] as? [[String: String]])
        #expect(donnees == [["type_code": "MEN", "amount": "123.40", "currency_code": "EUR", "value_percent": "0.00", "date": "2026-12-20"]])
    }

    // MARK: Réception

    @Test func lesFacturesRecuesArriventDansLesAchats() async throws {
        service.recues = [
            FactureRecue(id: 7, numero: "OVH-2026-118", fournisseur: "OVH", date: ClientSuperPDP.date("2026-12-01"),
                         montant: Decimal(string: "14.39")!, tva: Decimal(string: "2.40")!, designation: "Hébergement Perso"),
        ]
        let r = try await synchroniser()
        #expect(r.recues == 1)
        let achats = try contexte.fetch(FetchDescriptor<Achat>())
        let a = try #require(achats.first)
        #expect(a.fournisseur == "OVH" && a.numeroFacture == "OVH-2026-118")
        #expect(a.montant == Decimal(string: "14.39")! && a.tva == Decimal(string: "2.40")!)
        #expect(a.superpdpID == 7 && a.aVerifier && a.aUnJustificatif)
        #expect(a.nomJustificatif == "OVH OVH-2026-118.pdf")
        #expect(a.alertes.first?.contains("à vérifier") == true)
        #expect(r.curseurs.recues == 7)

        // Relue sans curseur (préférences perdues) : pas de doublon.
        _ = try await synchroniser()
        #expect(try contexte.fetch(FetchDescriptor<Achat>()).count == 1)
    }

    // MARK: Annuaire et Factur-X

    @Test func lAdresseDeLAnnuaireEstChoisieEtFigeeDansLeFacturX() throws {
        let entrees = [
            EntreeAnnuaire(adresse: "552032534", nom: "", estActive: false),
            EntreeAnnuaire(adresse: "552032534_compta", nom: "", estActive: true),
        ]
        #expect(AnnuaireFacturation.choisir(entrees, siret: "55203253400646") == "552032534_compta")
        #expect(AnnuaireFacturation.choisir(entrees + [EntreeAnnuaire(adresse: "552032534_55203253400646", nom: "", estActive: true)],
                                            siret: "55203253400646") == "552032534_55203253400646")
        #expect(AnnuaireFacturation.normaliser(" 0225:315143296_144471 ") == "315143296_144471")

        client.adresseFacturation = "315143296_144471"
        let f = try emise(800)
        let xml = String(decoding: FacturXML.xml(facture: f, entreprise: entreprise), as: UTF8.self)
        #expect(xml.contains(#"<ram:URIID schemeID="0225">315143296_144471</ram:URIID>"#))
        // Sans adresse d'annuaire, le SIREN reste l'adresse (vendeur).
        #expect(xml.contains(#"<ram:URIID schemeID="0225">732829320</ram:URIID>"#))
    }

    @Test func laBaseDeDemoNAccepteQueLeBacASable() async throws {
        let base = BaseDonnees(id: UUID(), nom: "Démo", fichier: "demo.store", dateCreation: Date(), estDemo: true)
        let coffre = CoffreMemoire()
        let etat = EtatSuperPDP()
        etat.charger(base: base, coffre: coffre, service: service, preferences: UserDefaults(suiteName: "essai-superpdp")!)
        service.entrepriseReponse.estBacASable = false
        await #expect(throws: ErreurSuperPDP.bacASableAttendu) {
            try await etat.enregistrer(clientID: "a", secret: "b", entreprise: entreprise)
        }
        #expect(!etat.estConfigure)

        service.entrepriseReponse.estBacASable = true
        // Le SIREN du compte (000000002) n'est pas celui de Mon entreprise : refusé, avec un SIRET proposé.
        let propose = try #require(AnnuaireFacturation.siretValide(pour: "000000002"))
        #expect(propose.hasPrefix("000000002") && IdentifiantsEntreprise.estSIRETValide(propose))
        await #expect(throws: ErreurSuperPDP.sirenDifferent(compte: "000000002", entreprise: "732829320", siretPropose: propose)) {
            try await etat.enregistrer(clientID: "a", secret: "b", entreprise: entreprise)
        }
        #expect(!etat.estConfigure)
        entreprise.siret = propose
        service.annuaireReponse = [EntreeAnnuaire(adresse: "315143296_144472", nom: "Burger Queen", estActive: true)]
        try await etat.enregistrer(clientID: " a ", secret: "b", entreprise: entreprise)
        #expect(etat.configuration?.identifiants == IdentifiantsSuperPDP(clientID: "a", secret: "b"))
        #expect(entreprise.adresseFacturation == "315143296_144472")
        #expect(ConfigurationSuperPDP.pour(base, coffre: coffre)?.bacASable == true)
    }
}

import Foundation
import SwiftData
import Observation
import SwiftUI

/// Application Super PDP enregistrée pour une base, avec ce que la plateforme en dit.
struct ConfigurationSuperPDP: Codable, Equatable {
    var identifiants: IdentifiantsSuperPDP
    var bacASable: Bool
    /// Nom de l'entreprise rattachée chez Super PDP.
    var entreprise: String

    /// « 1a2b…9z » : de quoi reconnaître l'application sans afficher le secret.
    var apercu: String {
        let id = identifiants.clientID
        return id.count > 10 ? "\(id.prefix(4))…\(id.suffix(4))" : id
    }

    static func pour(_ base: BaseDonnees, coffre: any CoffreStripe) -> ConfigurationSuperPDP? {
        guard let texte = coffre.lire(base: base.id),
              let c = try? JSONDecoder().decode(ConfigurationSuperPDP.self, from: Data(texte.utf8)),
              c.bacASable == base.estDemo else { return nil }
        return c
    }
}

/// Facture électronique pour la base ouverte : application Super PDP, envoi en arrière-plan, réception.
@MainActor
@Observable
final class EtatSuperPDP {
    private(set) var configuration: ConfigurationSuperPDP?
    var avertissements: [String] = []
    private(set) var derniereSynchronisation: Date?
    private(set) var dernierRapport: Transmission.Rapport?
    private(set) var synchronisationEnCours = false

    @ObservationIgnored private(set) var service: any ServiceSuperPDP = ClientSuperPDP()
    @ObservationIgnored private var coffre: any CoffreStripe = TrousseauStripe.superPDP
    @ObservationIgnored private var base: BaseDonnees?
    @ObservationIgnored private var preferences: UserDefaults = .standard

    init() {}

    var estConfigure: Bool { configuration != nil }

    func charger(base: BaseDonnees, coffre: any CoffreStripe, service: any ServiceSuperPDP, preferences: UserDefaults = .standard) {
        self.base = base
        self.coffre = coffre
        self.service = service
        self.preferences = preferences
        configuration = ConfigurationSuperPDP.pour(base, coffre: coffre)
    }

    /// Vérifie l'application auprès de Super PDP (entreprise vérifiée, bac à sable ou réel selon la base),
    /// range les identifiants dans le trousseau et complète mon adresse de facturation électronique.
    func enregistrer(clientID: String, secret: String, entreprise: Entreprise) async throws {
        guard let base else { return }
        let id = IdentifiantsSuperPDP(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines),
                                      secret: secret.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !id.clientID.isEmpty, !id.secret.isEmpty else { throw ErreurSuperPDP.identifiantsAbsents }
        let e = try await service.entreprise(id)
        if base.estDemo && !e.estBacASable { throw ErreurSuperPDP.bacASableAttendu }
        if !base.estDemo && e.estBacASable { throw ErreurSuperPDP.productionAttendue }
        // Super PDP refuse toute facture dont le vendeur n'est pas l'entreprise du compte.
        let monSiren = String(IdentifiantsEntreprise.chiffres(entreprise.siret).prefix(9))
        if e.numero.count == 9, e.numero.allSatisfy(\.isNumber), e.numero != monSiren {
            throw ErreurSuperPDP.sirenDifferent(compte: e.numero, entreprise: monSiren,
                                                siretPropose: base.estDemo ? AnnuaireFacturation.siretValide(pour: e.numero) : nil)
        }
        let c = ConfigurationSuperPDP(identifiants: id, bacASable: e.estBacASable, entreprise: e.nom)
        let texte = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        try coffre.enregistrer(texte, base: base.id)
        configuration = c
        if entreprise.adresseFacturation.isEmpty,
           let entrees = try? await service.annuaire(id, siren: e.numero),
           let adresse = AnnuaireFacturation.choisir(entrees, siret: entreprise.siret) ?? entrees.first(where: \.estActive)?.adresse {
            entreprise.adresseFacturation = adresse
        }
    }

    func retirer() {
        guard let base else { return }
        coffre.supprimer(base: base.id)
        configuration = nil
        dernierRapport = nil
    }

    /// Cherche l'adresse de facturation électronique d'un client dans l'annuaire.
    func chercherAdresse(siret: String) async throws -> String? {
        guard let configuration else { throw ErreurSuperPDP.identifiantsAbsents }
        let chiffres = IdentifiantsEntreprise.chiffres(siret)
        let entrees = try await service.annuaire(configuration.identifiants, siren: String(chiffres.prefix(9)))
        return AnnuaireFacturation.choisir(entrees, siret: chiffres)
    }

    /// Avant l'émission : renseigne l'adresse de l'annuaire du client s'il n'en a pas, pour qu'elle figure
    /// dans le Factur-X. Sans réponse de l'annuaire, le SIREN reste l'adresse.
    func completerAdresse(_ client: Client?) async {
        guard let client, client.type == .professionnel, client.adresseFacturation.isEmpty,
              IdentifiantsEntreprise.estSIRETValide(client.siret),
              let adresse = try? await chercherAdresse(siret: client.siret) else { return }
        client.adresseFacturation = adresse
    }

    private var cleCurseurs: String { "superpdp.curseurs.\(base?.id.uuidString ?? "")" }

    private var curseurs: Transmission.Curseurs {
        get {
            guard let d = preferences.data(forKey: cleCurseurs) else { return .init() }
            return (try? JSONDecoder().decode(Transmission.Curseurs.self, from: d)) ?? .init()
        }
        set { preferences.set(try? JSONEncoder().encode(newValue), forKey: cleCurseurs) }
    }

    /// Envoie la file, relève les statuts, déclare les encaissements et reçoit les factures fournisseurs.
    /// Sans `forcer`, ne repasse pas avant 10 minutes.
    @discardableResult
    func synchroniser(contexte: ModelContext, forcer: Bool = true) async -> Transmission.Rapport? {
        guard let configuration, !synchronisationEnCours else { return nil }
        if !forcer, let d = derniereSynchronisation, Date().timeIntervalSince(d) < 600 { return nil }
        synchronisationEnCours = true
        defer { synchronisationEnCours = false }
        let factures = (try? contexte.fetch(FetchDescriptor<Facture>(predicate: #Predicate { $0.estEmise }))) ?? []
        let achats = (try? contexte.fetch(FetchDescriptor<Achat>())) ?? []
        let rapport = await Transmission.synchroniser(factures: factures, achats: achats, contexte: contexte,
                                                      identifiants: configuration.identifiants, service: service,
                                                      curseurs: curseurs)
        curseurs = rapport.curseurs
        derniereSynchronisation = Date()
        dernierRapport = rapport
        avertissements += rapport.avertissements
        if rapport.recues > 0 {
            avertissements.append(rapport.recues == 1
                ? "Une facture fournisseur est arrivée par Super PDP : elle est dans Achats, à vérifier."
                : "\(rapport.recues) factures fournisseurs sont arrivées par Super PDP : elles sont dans Achats, à vérifier.")
        }
        return rapport
    }

    /// Après l'émission d'une facture : mise en file puis envoi immédiat.
    func apresEmission(_ facture: Facture, contexte: ModelContext) {
        guard estConfigure else { return }
        Transmission.mettreEnFile(facture)
        try? contexte.save()
        guard facture.transmission == .aTransmettre else { return }
        Task { await synchroniser(contexte: contexte) }
    }
}

extension EnvironmentValues {
    /// Coffre des identifiants Super PDP injectable.
    @Entry var coffreSuperPDP: any CoffreStripe = TrousseauStripe.superPDP
}

extension TrousseauStripe {
    /// Identifiants Super PDP : rangés comme les clés Stripe, sous un autre service du trousseau.
    static let superPDP = TrousseauStripe(service: "fr.factumac.superpdp", libelle: "FactuMac – Super PDP")
}

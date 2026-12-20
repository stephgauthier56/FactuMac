import Foundation
import SwiftData
import Observation

/// Paiement par carte pour la base ouverte : clé enregistrée, pointage des paiements, alertes.
@MainActor
@Observable
final class EtatStripe {
    private(set) var configuration: ConfigurationStripe?
    /// Anomalies relevées au pointage, montrées une fois puis effacées.
    var avertissements: [String] = []
    private(set) var derniereVerification: Date?
    private(set) var verificationEnCours = false

    @ObservationIgnored private(set) var service: any ServiceStripe = ClientStripe()
    @ObservationIgnored private var coffre: any CoffreStripe = TrousseauStripe()
    @ObservationIgnored private var base: BaseDonnees?

    init() {}

    var estConfigure: Bool { configuration != nil }

    func charger(base: BaseDonnees, coffre: any CoffreStripe, service: any ServiceStripe) {
        self.base = base
        self.coffre = coffre
        self.service = service
        configuration = ConfigurationStripe.pour(base, coffre: coffre)
    }

    /// Vérifie la clé auprès de Stripe puis la range dans le trousseau.
    func enregistrer(_ saisie: String) async throws {
        guard let base else { return }
        let c = try ConfigurationStripe.valider(saisie, demo: base.estDemo)
        try await service.verifier(cle: c.cle)
        try coffre.enregistrer(c.cle, base: base.id)
        configuration = c
    }

    func retirer() {
        guard let base else { return }
        coffre.supprimer(base: base.id)
        configuration = nil
    }

    @discardableResult
    func emettre(_ facture: Facture, entreprise: Entreprise, contexte: ModelContext) async throws -> String? {
        try await PaiementEnLigne.emettre(facture, entreprise: entreprise, contexte: contexte,
                                          configuration: configuration, service: service)
    }

    /// Pointe les paiements par carte reçus. Sans `forcer`, ne repasse pas avant 10 minutes.
    @discardableResult
    func synchroniser(_ factures: [Facture]? = nil, contexte: ModelContext, forcer: Bool = true) async -> PaiementEnLigne.Rapport {
        guard let configuration else { return .init() }
        if !forcer, let d = derniereVerification, Date().timeIntervalSince(d) < 600 { return .init() }
        verificationEnCours = true
        defer { verificationEnCours = false }
        let rapport = await PaiementEnLigne.synchroniser(factures, contexte: contexte,
                                                         configuration: configuration, service: service)
        if factures == nil { derniereVerification = Date() }
        avertissements += rapport.avertissements
        return rapport
    }
}

/// Émission d'une facture depuis l'interface : avec lien de paiement par carte quand Stripe est réglé,
/// puis envoi à la plateforme agréée quand Super PDP est réglé.
/// Un avertissement (lien non créé) s'affiche dans la fenêtre, la facture étant émise malgré tout.
@MainActor
enum EmissionFacture {
    static func emettre(_ facture: Facture, entreprise: Entreprise? = nil, contexte: ModelContext, stripe: EtatStripe?,
                        superpdp: EtatSuperPDP? = nil) async throws {
        let e = entreprise ?? .courante(contexte)
        // L'adresse de l'annuaire doit être connue avant d'être figée dans le Factur-X.
        if let superpdp, superpdp.estConfigure { await superpdp.completerAdresse(facture.client) }
        if let stripe, let avertissement = try await stripe.emettre(facture, entreprise: e, contexte: contexte) {
            stripe.avertissements.append(avertissement)
        } else if stripe == nil {
            try Emission.emettre(facture, entreprise: e, contexte: contexte)
        }
        superpdp?.apresEmission(facture, contexte: contexte)
    }
}

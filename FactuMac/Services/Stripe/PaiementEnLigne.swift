import Foundation
import SwiftData

enum ErreurPaiementEnLigne: LocalizedError {
    case emissionEnCours, pasDeReste, lienDejaActif

    var errorDescription: String? {
        switch self {
        case .emissionEnCours: "Une autre facture est en cours d'émission. Réessayez dans un instant."
        case .pasDeReste: "Il ne reste rien à payer sur cette facture."
        case .lienDejaActif: "Cette facture a déjà un lien de paiement actif."
        }
    }
}

/// Paiement par carte en ligne : un lien Stripe à usage unique par facture, imprimé sur le PDF
/// (avec son QR code) et repris dans l'e-mail ; les paiements reçus sont pointés automatiquement.
///
/// Aucun serveur : FactuMac interroge Stripe quand il est ouvert. Un paiement par carte n'apparaît
/// donc qu'à l'ouverture suivante de l'app (ou par « Vérifier les paiements par carte »).
@MainActor
enum PaiementEnLigne {
    /// En dessous, Stripe refuse le paiement par carte.
    static let montantMinimum: Decimal = Decimal(string: "0.50")!

    private static var emissionEnCours = false
    private static var synchronisationEnCours = false

    /// La facture recevra un lien de paiement à l'émission.
    static func eligible(_ f: Facture) -> Bool {
        f.type != .avoir && f.proposerPaiementCarte && f.totaux.netAPayer >= montantMinimum
    }

    static func centimes(_ montant: Decimal) -> Int {
        NSDecimalNumber(decimal: Montant.arrondi(montant * 100, decimales: 0)).intValue
    }

    /// Libellé vu par le client sur la page de paiement et sur son relevé Stripe.
    static func libelle(_ f: Facture, numero: String) -> String {
        let objet = f.objet.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(f.type.libelle) \(numero)" + (objet.isEmpty ? "" : " – \(objet)")
    }

    static func reference(_ p: PaiementStripe) -> String { "Stripe \(p.sessionID)" }

    // MARK: - Émission

    /// Émet la facture. Si une clé Stripe est enregistrée et que la facture s'y prête, son lien de paiement
    /// est créé juste avant, pour être imprimé sur le PDF. Si Stripe ne répond pas, la facture est émise
    /// quand même, sans lien, et un avertissement est renvoyé.
    @discardableResult
    static func emettre(_ facture: Facture, entreprise: Entreprise, contexte: ModelContext,
                        configuration: ConfigurationStripe?, service: any ServiceStripe,
                        le date: Date = Date()) async throws -> String? {
        guard let configuration, eligible(facture) else {
            try Emission.emettre(facture, entreprise: entreprise, contexte: contexte, le: date)
            await apresEmission(facture, contexte: contexte, configuration: configuration, service: service)
            return nil
        }
        guard !facture.estEmise else { throw ErreurEmission.dejaEmis }
        let problemes = Validation.problemes(facture: facture, entreprise: entreprise)
        guard problemes.isEmpty else { throw ErreurEmission.incomplet(problemes) }
        guard !emissionEnCours else { throw ErreurPaiementEnLigne.emissionEnCours }
        emissionEnCours = true
        defer { emissionEnCours = false }

        // Numéro attendu : les émissions avec lien passent une par une, il ne peut pas changer d'ici là.
        let numero = try Numerotation.prochain(Numerotation.prefixeFacture, date: date, contexte: contexte)
        let lien: LienStripe
        do {
            lien = try await service.creerLien(cle: configuration.cle, centimes: centimes(facture.totaux.netAPayer),
                                               libelle: libelle(facture, numero: numero),
                                               metadonnees: ["factumac_numero": numero])
        } catch {
            try Emission.emettre(facture, entreprise: entreprise, contexte: contexte, le: date)
            return "La facture est émise sans lien de paiement par carte. \(error.localizedDescription)\n\nVous pourrez en créer un depuis la fiche de la facture."
        }
        do {
            try Emission.emettre(facture, entreprise: entreprise, contexte: contexte, le: date, lien: lien)
        } catch {
            try? await service.modifierLien(cle: configuration.cle, id: lien.id, actif: false, metadonnees: [:])
            throw error
        }
        if let n = facture.numero, n != numero {
            try? await service.modifierLien(cle: configuration.cle, id: lien.id, actif: nil, metadonnees: ["factumac_numero": n])
        }
        return nil
    }

    /// Un avoir change ce que doit le client : le lien de la facture corrigée ne demande plus le bon montant.
    private static func apresEmission(_ facture: Facture, contexte: ModelContext,
                                      configuration: ConfigurationStripe?, service: any ServiceStripe) async {
        guard facture.type == .avoir, let origine = facture.factureOrigine, origine.lienPaiementActif,
              let configuration else { return }
        try? await desactiver(origine, contexte: contexte, configuration: configuration, service: service)
    }

    // MARK: - Lien après coup

    /// Lien pour une facture déjà émise (émise sans Stripe, ou dont le lien a été désactivé) :
    /// il demande le reste dû. Le PDF archivé ne change pas ; le lien est repris dans l'e-mail.
    static func creerLien(_ facture: Facture, contexte: ModelContext,
                          configuration: ConfigurationStripe, service: any ServiceStripe) async throws {
        guard !facture.lienPaiementActif else { throw ErreurPaiementEnLigne.lienDejaActif }
        guard facture.estAEncaisser else { throw ErreurPaiementEnLigne.pasDeReste }
        let reste = facture.resteDu
        guard reste >= montantMinimum else { throw ErreurStripe.montantTropFaible }
        let numero = facture.numero ?? ""
        let lien = try await service.creerLien(cle: configuration.cle, centimes: centimes(reste),
                                               libelle: libelle(facture, numero: numero),
                                               metadonnees: ["factumac_numero": numero])
        facture.lienPaiementURL = lien.url
        facture.lienPaiementID = lien.id
        facture.lienPaiementActif = true
        facture.lienPaiementTest = lien.estTest
        facture.lienPaiementMontant = reste
        try contexte.save()
    }

    /// Le client ne peut plus payer par ce lien.
    static func desactiver(_ facture: Facture, contexte: ModelContext,
                           configuration: ConfigurationStripe, service: any ServiceStripe) async throws {
        guard facture.lienPaiementActif else { return }
        try await service.modifierLien(cle: configuration.cle, id: facture.lienPaiementID, actif: false, metadonnees: [:])
        facture.lienPaiementActif = false
        try contexte.save()
    }

    // MARK: - Pointage

    struct Rapport {
        var encaissements: [Paiement] = []
        /// Anomalies à montrer (double paiement, clé refusée…). Les coupures de réseau restent silencieuses.
        var avertissements: [String] = []
    }

    /// Pointe les paiements par carte reçus sur les liens actifs, puis désactive les liens
    /// qui ne correspondent plus au reste dû (facture réglée, avoir, paiement partiel par un autre moyen).
    static func synchroniser(_ factures: [Facture]? = nil, contexte: ModelContext,
                             configuration: ConfigurationStripe, service: any ServiceStripe) async -> Rapport {
        var rapport = Rapport()
        guard !synchronisationEnCours else { return rapport }
        synchronisationEnCours = true
        defer { synchronisationEnCours = false }

        let liste = factures ?? ((try? contexte.fetch(FetchDescriptor<Facture>(predicate: #Predicate { $0.lienPaiementActif }))) ?? [])
        // Un lien de test ne se lit qu'avec une clé de test, et inversement.
        boucle: for f in liste where f.lienPaiementActif && f.lienPaiementTest == configuration.estTest {
            let numero = f.numero ?? ""
            do {
                for recu in try await service.paiements(cle: configuration.cle, lien: f.lienPaiementID) {
                    let ref = reference(recu)
                    guard !f.paiements.contains(where: { $0.reference == ref }) else { continue }
                    let montant = Decimal(recu.centimes) / 100
                    if f.estAEncaisser && montant <= f.resteDu {
                        rapport.encaissements.append(
                            try Encaissement.enregistrer(montant, sur: f, le: recu.date, mode: .carte, reference: ref, contexte: contexte))
                    } else {
                        rapport.avertissements.append(
                            "Facture \(numero) : un paiement par carte de \(Montant.texte(montant)) a été reçu le \(ContenuDocument.date(recu.date)), alors qu'il ne restait que \(Montant.texte(f.resteDu)) à payer. Il n'a pas été enregistré : vérifiez dans Stripe s'il faut rembourser le client.")
                    }
                }
                if !f.estAEncaisser || f.resteDu != f.lienPaiementMontant {
                    try await desactiver(f, contexte: contexte, configuration: configuration, service: service)
                }
            } catch is URLError {
                break boucle  // Pas de réseau : on réessaiera plus tard, sans rien signaler.
            } catch let e as ErreurStripe {
                switch e {
                case .reponse:
                    rapport.avertissements.append("Facture \(numero) : \(e.localizedDescription)")
                default:
                    // Clé refusée, droit manquant… : inutile d'insister sur les autres factures.
                    rapport.avertissements.append(e.localizedDescription)
                    break boucle
                }
            } catch {
                rapport.avertissements.append("Facture \(numero) : \(error.localizedDescription)")
            }
        }
        return rapport
    }
}

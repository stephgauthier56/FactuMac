import Foundation
import Security
import SwiftUI

/// Rangement des clés Stripe : une clé par base, jamais dans la base elle-même
/// (elle n'apparaît donc ni dans les sauvegardes ni dans les copies de la base).
protocol CoffreStripe: Sendable {
    func lire(base: UUID) -> String?
    func enregistrer(_ cle: String, base: UUID) throws
    func supprimer(base: UUID)
}

/// Clés rangées dans le trousseau de session macOS.
struct TrousseauStripe: CoffreStripe {
    /// Service du trousseau : « fr.factumac.stripe » pour Stripe, « fr.factumac.superpdp » pour Super PDP.
    var service = "fr.factumac.stripe"
    var libelle = "FactuMac – clé Stripe"

    private func requete(_ base: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: base.uuidString]
    }

    func lire(base: UUID) -> String? {
        var q = requete(base)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var resultat: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &resultat) == errSecSuccess,
              let donnees = resultat as? Data else { return nil }
        return String(data: donnees, encoding: .utf8)
    }

    func enregistrer(_ cle: String, base: UUID) throws {
        supprimer(base: base)
        var q = requete(base)
        q[kSecValueData as String] = Data(cle.utf8)
        q[kSecAttrLabel as String] = libelle
        let statut = SecItemAdd(q as CFDictionary, nil)
        guard statut == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(statut),
                          userInfo: [NSLocalizedDescriptionKey: "La clé n'a pas pu être rangée dans le trousseau (\(statut))."])
        }
    }

    func supprimer(base: UUID) {
        SecItemDelete(requete(base) as CFDictionary)
    }
}

/// Coffre en mémoire, pour les tests et les aperçus.
final class CoffreMemoire: CoffreStripe, @unchecked Sendable {
    private var cles: [UUID: String] = [:]
    private let verrou = NSLock()
    init() {}
    func lire(base: UUID) -> String? { verrou.withLock { cles[base] } }
    func enregistrer(_ cle: String, base: UUID) throws { verrou.withLock { cles[base] = cle } }
    func supprimer(base: UUID) { verrou.withLock { cles[base] = nil } }
}

/// Clé Stripe prête à l'emploi pour une base.
struct ConfigurationStripe: Equatable {
    var cle: String
    var estTest: Bool

    /// Contrôle une clé saisie : format reconnu, et clé de test seulement dans une base de démonstration.
    static func valider(_ saisie: String, demo: Bool) throws -> ConfigurationStripe {
        let cle = saisie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let test = ClientStripe.estCleTest(cle) else { throw ErreurStripe.cleMalFormee }
        if demo && !test { throw ErreurStripe.cleReelleDansDemo }
        return ConfigurationStripe(cle: cle, estTest: test)
    }

    /// Clé enregistrée pour la base, si elle est utilisable.
    static func pour(_ base: BaseDonnees, coffre: any CoffreStripe) -> ConfigurationStripe? {
        guard let cle = coffre.lire(base: base.id) else { return nil }
        return try? valider(cle, demo: base.estDemo)
    }

    /// « rk_test_…a1b2 » : de quoi reconnaître la clé sans l'afficher.
    var apercu: String {
        let prefixe = cle.components(separatedBy: "_").prefix(2).joined(separator: "_")
        return "\(prefixe)_…\(cle.suffix(4))"
    }
}

extension EnvironmentValues {
    /// Coffre des clés Stripe injectable.
    @Entry var coffreStripe: any CoffreStripe = TrousseauStripe()
}

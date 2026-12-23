import Foundation
import Security

/// Rangement des clés d'accès (Stripe, Super PDP) : une par service et par base, jamais dans la base elle-même
/// (elle n'apparaît donc ni dans les sauvegardes ni dans les copies de la base).
protocol CoffreCles: Sendable {
    func lire(base: UUID) -> String?
    func enregistrer(_ cle: String, base: UUID) throws
    func supprimer(base: UUID)
}

/// Clés rangées dans le trousseau de session macOS.
struct Trousseau: CoffreCles {
    /// Nom du service dans le trousseau. Ne pas le changer : les clés déjà enregistrées ne seraient plus retrouvées.
    let service: String
    let libelle: String

    static let stripe = Trousseau(service: "fr.factumac.stripe", libelle: "FactuMac – clé Stripe")
    static let superPDP = Trousseau(service: "fr.factumac.superpdp", libelle: "FactuMac – Super PDP")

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

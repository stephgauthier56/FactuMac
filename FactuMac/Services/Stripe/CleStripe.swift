import Foundation
import SwiftUI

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
    static func pour(_ base: BaseDonnees, coffre: any CoffreCles) -> ConfigurationStripe? {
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
    @Entry var coffreStripe: any CoffreCles = Trousseau.stripe
}

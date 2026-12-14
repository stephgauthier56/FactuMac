import Foundation
import SwiftData

/// Dernier numéro attribué dans une série (ex. « F-2026 »).
@Model
final class Compteur {
    @Attribute(.unique) var serie: String = ""
    var dernier: Int = 0

    init(serie: String) {
        self.serie = serie
    }
}

/// Identité figée d'un émetteur ou d'un client au moment de l'émission d'un document.
struct Coordonnees: Codable, Hashable {
    var nom: String
    var complementNom: String = ""
    var adresse: [String]
    var siret: String = ""
    var tvaIntracom: String = ""
    var codeAPE: String = ""
    var email: String = ""
    var telephone: String = ""
    var estProfessionnel: Bool = true

    var siren: String { String(IdentifiantsEntreprise.chiffres(siret).prefix(9)) }

    init(nom: String, complementNom: String = "", adresse: [String], siret: String = "", tvaIntracom: String = "",
         codeAPE: String = "", email: String = "", telephone: String = "", estProfessionnel: Bool = true) {
        self.nom = nom
        self.complementNom = complementNom
        self.adresse = adresse
        self.siret = siret
        self.tvaIntracom = tvaIntracom
        self.codeAPE = codeAPE
        self.email = email
        self.telephone = telephone
        self.estProfessionnel = estProfessionnel
    }

    init(entreprise e: Entreprise) {
        self.init(
            nom: e.denominationLegale,
            complementNom: e.nomCommercial,
            adresse: Self.lignes(e.adresse, e.complementAdresse, "\(e.codePostal) \(e.ville)"),
            siret: e.siret,
            codeAPE: e.codeAPE,
            email: e.email,
            telephone: e.telephone
        )
    }

    init(client c: Client) {
        let pays = c.pays.trimmingCharacters(in: .whitespaces)
        self.init(
            nom: c.nomAffiche,
            complementNom: c.raisonSociale.isEmpty ? "" : c.nomContact,
            adresse: Self.lignes(c.adresse, c.complementAdresse, "\(c.codePostal) \(c.ville)",
                                 pays.caseInsensitiveCompare("France") == .orderedSame ? "" : pays),
            siret: c.siret,
            tvaIntracom: c.tvaIntracom,
            email: c.email,
            estProfessionnel: c.type == .professionnel
        )
    }

    private static func lignes(_ valeurs: String...) -> [String] {
        valeurs.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func encode() -> Data? { try? JSONEncoder().encode(self) }

    static func decode(_ data: Data?) -> Coordonnees? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Coordonnees.self, from: data)
    }
}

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
    /// Adresse détaillée, pour les données structurées Factur-X. Absente des documents émis avant la v0.8.
    var postale: AdressePostale?
    /// Adresse de facturation électronique (annuaire) ; absente avant la v1.2 : le SIREN en tient lieu.
    var adresseElectronique: String?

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
        postale = AdressePostale(ligne1: e.adresse, ligne2: e.complementAdresse, codePostal: e.codePostal,
                                 ville: e.ville, pays: "France")
        adresseElectronique = e.adresseFacturation.isEmpty ? nil : e.adresseFacturation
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
        postale = AdressePostale(ligne1: c.adresse, ligne2: c.complementAdresse, codePostal: c.codePostal,
                                 ville: c.ville, pays: pays.isEmpty ? "France" : pays)
        if c.type == .professionnel && !c.adresseFacturation.isEmpty { adresseElectronique = c.adresseFacturation }
    }

    /// Adresse de facturation électronique (schéma 0225) : celle de l'annuaire, à défaut le SIREN.
    var adresseFacturation: String? {
        if let a = adresseElectronique, !a.isEmpty { return a }
        return siren.count == 9 ? siren : nil
    }

    /// Adresse détaillée ; à défaut, reconstituée à partir des lignes imprimées (« 56000 Vannes »).
    var adressePostale: AdressePostale {
        if let postale { return postale }
        var a = AdressePostale()
        var avant: [String] = []
        var apres: [String] = []
        var trouve = false
        for ligne in adresse {
            if !trouve, let m = ligne.firstMatch(of: #/^(\d{5})\s+(.+)$/#) {
                a.codePostal = String(m.1)
                a.ville = String(m.2)
                trouve = true
            } else if trouve {
                apres.append(ligne)
            } else {
                avant.append(ligne)
            }
        }
        a.ligne1 = avant.first ?? ""
        a.ligne2 = avant.dropFirst().joined(separator: ", ")
        a.pays = apres.last ?? "France"
        return a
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

/// Adresse décomposée (rue, complément, code postal, ville, pays en toutes lettres).
struct AdressePostale: Codable, Hashable {
    var ligne1 = ""
    var ligne2 = ""
    var codePostal = ""
    var ville = ""
    var pays = "France"

    /// Code pays ISO 3166 (« FR ») d'après le nom saisi en français ; FR par défaut.
    var codePays: String {
        let nom = pays.trimmingCharacters(in: .whitespaces)
        if nom.isEmpty || nom.compare("France", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return "FR" }
        if nom.count == 2, nom == nom.uppercased() { return nom }
        let fr = Locale(identifier: "fr_FR")
        for region in Locale.Region.isoRegions {
            if let libelle = fr.localizedString(forRegionCode: region.identifier),
               libelle.compare(nom, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
                return region.identifier
            }
        }
        return "FR"
    }
}

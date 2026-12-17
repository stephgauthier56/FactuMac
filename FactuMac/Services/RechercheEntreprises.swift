import Foundation
import SwiftUI

/// Établissement retrouvé dans l'annuaire public des entreprises.
struct EntrepriseTrouvee: Identifiable, Hashable, Sendable {
    var siren: String
    var siret: String
    var nom: String
    var adresse: String
    var codePostal: String
    var ville: String
    var codeNAF: String
    var estSiege: Bool
    var estActive: Bool

    var id: String { siret.isEmpty ? siren : siret }
    var tvaIntracom: String? { IdentifiantsEntreprise.numeroTVA(siren: siren) }
}

protocol RechercheEntreprises: Sendable {
    /// Recherche par SIRET, SIREN ou nom.
    func rechercher(_ requete: String) async throws -> [EntrepriseTrouvee]
}

enum ErreurRecherche: LocalizedError, Equatable {
    case requeteVide
    case tropDeRequetes
    case reponseHTTP(Int)

    var errorDescription: String? {
        switch self {
        case .requeteVide: "Saisissez un SIRET, un SIREN ou un nom d'entreprise."
        case .tropDeRequetes: "Trop de recherches en peu de temps. Réessayez dans quelques secondes."
        case .reponseHTTP(let code): "Le service de recherche a répondu avec une erreur (\(code))."
        }
    }
}

/// Client de l'API publique et gratuite https://recherche-entreprises.api.gouv.fr
/// (données INSEE / RNE, sans clé d'API, limitée à 7 requêtes par seconde).
struct RechercheEntreprisesAPI: RechercheEntreprises {
    var session: URLSession = .shared
    static let urlBase = URL(string: "https://recherche-entreprises.api.gouv.fr/search")!

    func rechercher(_ requete: String) async throws -> [EntrepriseTrouvee] {
        let texte = requete.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texte.isEmpty else { throw ErreurRecherche.requeteVide }

        let q = Self.normaliser(texte)
        let siretRecherche = q.count == 14 && q.allSatisfy { $0.isASCII && $0.isNumber } ? q : nil

        var composants = URLComponents(url: Self.urlBase, resolvingAgainstBaseURL: false)!
        composants.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "per_page", value: "10"),
        ]
        var demande = URLRequest(url: composants.url!)
        demande.setValue("application/json", forHTTPHeaderField: "Accept")
        demande.timeoutInterval = 15

        let (donnees, reponse) = try await session.data(for: demande)
        if let http = reponse as? HTTPURLResponse {
            if http.statusCode == 429 { throw ErreurRecherche.tropDeRequetes }
            guard (200..<300).contains(http.statusCode) else { throw ErreurRecherche.reponseHTTP(http.statusCode) }
        }
        return try Self.decoder(donnees, siretRecherche: siretRecherche)
    }

    /// Un SIRET ou un SIREN peut être collé avec des espaces (même insécables), des points ou des tirets :
    /// l'API ne trouve rien si on ne lui envoie pas les chiffres seuls. Un nom d'entreprise est laissé tel quel.
    static func normaliser(_ texte: String) -> String {
        let chiffres = IdentifiantsEntreprise.chiffres(texte)
        guard !texte.contains(where: \.isLetter), chiffres.count == 9 || chiffres.count == 14 else { return texte }
        return chiffres
    }

    // MARK: - Décodage

    private struct Reponse: Decodable {
        var results: [Resultat]
    }

    private struct Resultat: Decodable {
        var siren: String
        var nomComplet: String?
        var nomRaisonSociale: String?
        var activitePrincipale: String?
        var etatAdministratif: String?
        var siege: Etablissement?
        var matchingEtablissements: [Etablissement]?
    }

    private struct Etablissement: Decodable {
        var siret: String?
        var adresse: String?
        var codePostal: String?
        var libelleCommune: String?
        var activitePrincipale: String?
        var etatAdministratif: String?
        var estSiege: Bool?
    }

    /// Transforme la réponse JSON de l'API. Quand on cherche un SIRET précis,
    /// on retient cet établissement plutôt que le siège.
    static func decoder(_ donnees: Data, siretRecherche: String?) throws -> [EntrepriseTrouvee] {
        let decodeur = JSONDecoder()
        decodeur.keyDecodingStrategy = .convertFromSnakeCase
        let reponse = try decodeur.decode(Reponse.self, from: donnees)

        return reponse.results.map { resultat in
            let etablissements = [resultat.siege].compactMap { $0 } + (resultat.matchingEtablissements ?? [])
            let etablissement = siretRecherche.flatMap { siret in etablissements.first { $0.siret == siret } }
                ?? resultat.siege
                ?? etablissements.first

            let codePostal = etablissement?.codePostal ?? ""
            let ville = etablissement?.libelleCommune ?? ""
            let etat = etablissement?.etatAdministratif ?? resultat.etatAdministratif

            return EntrepriseTrouvee(
                siren: resultat.siren,
                siret: etablissement?.siret ?? "",
                nom: resultat.nomRaisonSociale ?? resultat.nomComplet ?? "",
                adresse: ligneVoie(etablissement?.adresse ?? "", codePostal: codePostal),
                codePostal: codePostal,
                ville: ville,
                codeNAF: etablissement?.activitePrincipale ?? resultat.activitePrincipale ?? "",
                estSiege: etablissement?.estSiege ?? (etablissement?.siret == resultat.siege?.siret),
                estActive: etat == "A"
            )
        }
    }

    /// L'API renvoie l'adresse complète (« 17 BD DU MONTPARNASSE 75006 PARIS ») :
    /// on ne garde que la partie avant le code postal.
    static func ligneVoie(_ adresse: String, codePostal: String) -> String {
        guard !codePostal.isEmpty, let plage = adresse.range(of: codePostal, options: .backwards) else {
            return adresse
        }
        return adresse[..<plage.lowerBound].trimmingCharacters(in: .whitespaces)
    }
}

extension EnvironmentValues {
    /// Service de recherche injectable (remplaçable dans les aperçus et les tests).
    @Entry var rechercheEntreprises: any RechercheEntreprises = RechercheEntreprisesAPI()
}

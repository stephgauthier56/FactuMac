import CryptoKit
import Foundation
import SwiftData

/// Taux et seuils publiés avec les mises à jour de FactuMac (dépôt FactuMac-releases), signés avec la même
/// clé que l'application. Ils évitent de ressaisir les valeurs quand la loi change.
///
/// Des valeurs saisies ou vérifiées par l'utilisateur ne sont jamais remplacées.
struct FichierTaux: Equatable {
    /// Date de publication (« 2027-01-05 ») : seul un fichier plus récent remplace le précédent.
    let version: String
    /// Année → nom de la valeur → montant ou pourcentage.
    let annees: [Int: [String: Decimal]]

    enum Erreur: Error { case signature, contenu }

    private struct Brut: Decodable {
        let version: String
        /// Nombres écrits en texte (« 25.6 ») pour rester exacts.
        let annees: [String: [String: String]]
    }

    /// Vérifie la signature Ed25519 puis lit le fichier. Un fichier incomplet est refusé en entier.
    init(donnees: Data, signature: String, clePublique: String) throws {
        guard let cle = Data(base64Encoded: clePublique),
              let sceau = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)),
              let publique = try? Curve25519.Signing.PublicKey(rawRepresentation: cle),
              publique.isValidSignature(sceau, for: donnees) else { throw Erreur.signature }
        let brut = try JSONDecoder().decode(Brut.self, from: donnees)
        guard brut.version.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil else { throw Erreur.contenu }
        var annees: [Int: [String: Decimal]] = [:]
        for (annee, textes) in brut.annees {
            guard let a = Int(annee) else { throw Erreur.contenu }
            var valeurs: [String: Decimal] = [:]
            for v in ParametresFiscaux.valeursLegales {
                guard let texte = textes[v.nom], let n = Decimal(string: texte, locale: Locale(identifier: "en_US_POSIX")),
                      n >= 0, !v.nom.hasPrefix("taux") || n <= 100 else { throw Erreur.contenu }
                valeurs[v.nom] = n
            }
            annees[a] = valeurs
        }
        version = brut.version
        self.annees = annees
    }

    /// Met à jour les années qui attendent une vérification, ou déjà remplies par un fichier plus ancien.
    /// Rend les années modifiées.
    @discardableResult
    func appliquer(a parametres: [ParametresFiscaux]) -> [Int] {
        var modifiees: [Int] = []
        for p in parametres {
            guard let valeurs = annees[p.annee], !p.verifie || !p.versionTaux.isEmpty, version > p.versionTaux else { continue }
            for v in ParametresFiscaux.valeursLegales { if let n = valeurs[v.nom] { p[keyPath: v.chemin] = n } }
            p.verifie = true
            p.versionTaux = version
            modifiees.append(p.annee)
        }
        return modifiees.sorted()
    }
}

enum TauxDistants {
    private static let adresse = URL(string: "https://raw.githubusercontent.com/stephgauthier56/FactuMac-releases/main/")!

    /// Cherche des taux publiés et les applique. Hors connexion, sans fichier ou signature invalide : rien ne change.
    @MainActor
    static func actualiser(contexte: ModelContext) async {
        guard NSClassFromString("XCTestCase") == nil,
              let cle = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !cle.isEmpty,
              let donnees = await telecharger("taux.json"), let sceau = await telecharger("taux.json.sig"),
              let fichier = try? FichierTaux(donnees: donnees, signature: String(decoding: sceau, as: UTF8.self), clePublique: cle)
        else { return }
        _ = ParametresFiscaux.pour(Calendar.current.component(.year, from: Date()), contexte: contexte)
        let parametres = (try? contexte.fetch(FetchDescriptor<ParametresFiscaux>())) ?? []
        if !fichier.appliquer(a: parametres).isEmpty { try? contexte.save() }
    }

    private static func telecharger(_ nom: String) async -> Data? {
        let requete = URLRequest(url: adresse.appending(path: nom), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        guard let (donnees, reponse) = try? await URLSession.shared.data(for: requete),
              (reponse as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return donnees
    }
}

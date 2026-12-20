import Foundation
import SwiftUI

/// Lien de paiement Stripe (« Payment Link ») créé pour une facture.
struct LienStripe: Equatable, Sendable {
    var id: String
    var url: String
    /// Créé avec une clé de test : aucun argent réel ne circule.
    var estTest: Bool
}

/// Paiement réussi reçu par un lien de paiement (session Checkout terminée et payée).
struct PaiementStripe: Equatable, Sendable {
    var sessionID: String
    /// Montant payé par le client, en centimes.
    var centimes: Int
    var date: Date
}

enum ErreurStripe: LocalizedError, Equatable {
    case cleAbsente
    case cleMalFormee
    case cleReelleDansDemo
    case cleRefusee
    case droitManquant(String)
    case montantTropFaible
    case reponse(Int, String)
    case reponseIllisible

    var errorDescription: String? {
        switch self {
        case .cleAbsente: "Aucune clé Stripe n'est enregistrée pour cette base."
        case .cleMalFormee: "Cette clé ne ressemble pas à une clé Stripe (elle commence par « rk_test_ », « rk_live_ », « sk_test_ » ou « sk_live_»)."
        case .cleReelleDansDemo: "La base de démonstration n'accepte qu'une clé de test (rk_test_…), pour qu'aucun paiement réel ne soit possible."
        case .cleRefusee: "Stripe refuse cette clé : elle est erronée, expirée ou supprimée."
        case .droitManquant(let message): "La clé n'a pas tous les droits nécessaires. Stripe indique : \(message)"
        case .montantTropFaible: "Stripe n'accepte pas de paiement par carte en dessous de 0,50 €."
        case .reponse(let code, let message): "Stripe a répondu avec une erreur (\(code)) : \(message)"
        case .reponseIllisible: "La réponse de Stripe est illisible."
        }
    }
}

/// Accès à l'API Stripe, remplaçable dans les tests.
protocol ServiceStripe: Sendable {
    /// Vérifie que la clé est valide et qu'elle a les droits dont FactuMac a besoin.
    func verifier(cle: String) async throws
    /// Crée un lien de paiement à usage unique pour un montant donné.
    func creerLien(cle: String, centimes: Int, libelle: String, metadonnees: [String: String]) async throws -> LienStripe
    /// Active ou désactive un lien, et complète ses métadonnées.
    func modifierLien(cle: String, id: String, actif: Bool?, metadonnees: [String: String]) async throws
    /// Paiements réussis reçus par un lien.
    func paiements(cle: String, lien id: String) async throws -> [PaiementStripe]
}

/// Client de l'API REST de Stripe (https://api.stripe.com), sans bibliothèque tierce.
struct ClientStripe: ServiceStripe {
    var session: URLSession = .shared
    static let urlBase = URL(string: "https://api.stripe.com/v1/")!
    /// Version d'API figée : les prix créés à la volée dans un lien (`price_data`) existent depuis celle-ci.
    static let version = "2025-07-30.basil"

    /// Clé de test ou réelle d'après son préfixe ; `nil` si ce n'est pas une clé secrète ou restreinte.
    static func estCleTest(_ cle: String) -> Bool? {
        let c = cle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard c.count > 12, !c.contains(where: \.isWhitespace) else { return nil }
        if c.hasPrefix("rk_test_") || c.hasPrefix("sk_test_") { return true }
        if c.hasPrefix("rk_live_") || c.hasPrefix("sk_live_") { return false }
        return nil
    }

    func verifier(cle: String) async throws {
        _ = try await requete(cle: cle, chemin: "payment_links", parametres: [("limit", "1")], methode: "GET")
        _ = try await requete(cle: cle, chemin: "checkout/sessions", parametres: [("limit", "1")], methode: "GET")
    }

    func creerLien(cle: String, centimes: Int, libelle: String, metadonnees: [String: String]) async throws -> LienStripe {
        guard centimes >= 50 else { throw ErreurStripe.montantTropFaible }
        let donnees = try await requete(cle: cle, chemin: "payment_links",
                                        parametres: Self.parametresCreation(centimes: centimes, libelle: libelle, metadonnees: metadonnees))
        let objet = try Self.decoder(ObjetLien.self, donnees)
        return LienStripe(id: objet.id, url: objet.url, estTest: !(objet.livemode ?? false))
    }

    func modifierLien(cle: String, id: String, actif: Bool?, metadonnees: [String: String]) async throws {
        var p: [(String, String)] = []
        if let actif { p.append(("active", actif ? "true" : "false")) }
        for (k, v) in metadonnees.sorted(by: { $0.key < $1.key }) { p.append(("metadata[\(k)]", v)) }
        guard !p.isEmpty else { return }
        _ = try await requete(cle: cle, chemin: "payment_links/\(id)", parametres: p)
    }

    func paiements(cle: String, lien id: String) async throws -> [PaiementStripe] {
        var resultat: [PaiementStripe] = []
        var apres: String?
        repeat {
            var p = [("payment_link", id), ("status", "complete"), ("limit", "100")]
            if let apres { p.append(("starting_after", apres)) }
            let donnees = try await requete(cle: cle, chemin: "checkout/sessions", parametres: p, methode: "GET")
            let page = try Self.decoder(ListeSessions.self, donnees)
            resultat += Self.paiementsPayes(page.data)
            apres = page.hasMore ? page.data.last?.id : nil
        } while apres != nil
        return resultat
    }

    // MARK: - Requêtes

    /// Paramètres de création d'un lien : un seul paiement, par carte (Apple Pay et Google Pay compris).
    static func parametresCreation(centimes: Int, libelle: String, metadonnees: [String: String]) -> [(String, String)] {
        var p: [(String, String)] = [
            ("line_items[0][price_data][currency]", "eur"),
            ("line_items[0][price_data][unit_amount]", String(centimes)),
            ("line_items[0][price_data][product_data][name]", libelle),
            ("line_items[0][quantity]", "1"),
            ("payment_method_types[0]", "card"),
            ("restrictions[completed_sessions][limit]", "1"),
            ("payment_intent_data[description]", libelle),
        ]
        for (k, v) in metadonnees.sorted(by: { $0.key < $1.key }) {
            p.append(("metadata[\(k)]", v))
            p.append(("payment_intent_data[metadata][\(k)]", v))
        }
        return p
    }

    /// Encodage `application/x-www-form-urlencoded` attendu par Stripe.
    static func encoder(_ parametres: [(String, String)]) -> String {
        var autorises = CharacterSet.alphanumerics
        autorises.insert(charactersIn: "-._~")
        func e(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: autorises) ?? s }
        return parametres.map { "\(e($0.0))=\(e($0.1))" }.joined(separator: "&")
    }

    private func requete(cle: String, chemin: String, parametres: [(String, String)], methode: String = "POST") async throws -> Data {
        guard Self.estCleTest(cle) != nil else { throw ErreurStripe.cleMalFormee }
        var url = Self.urlBase.appending(path: chemin)
        let corps = Self.encoder(parametres)
        if methode == "GET", !corps.isEmpty { url = URL(string: url.absoluteString + "?" + corps)! }
        var demande = URLRequest(url: url)
        demande.httpMethod = methode
        demande.timeoutInterval = 20
        demande.setValue("Bearer \(cle.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        demande.setValue(Self.version, forHTTPHeaderField: "Stripe-Version")
        if methode == "POST" {
            demande.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            demande.httpBody = Data(corps.utf8)
        }
        let (donnees, reponse) = try await session.data(for: demande)
        let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Self.erreur(code: code, donnees: donnees) }
        return donnees
    }

    // MARK: - Décodage

    private struct ObjetLien: Decodable {
        var id: String
        var url: String
        var livemode: Bool?
    }

    struct Session: Decodable {
        var id: String
        var amountTotal: Int?
        var created: Int
        var paymentStatus: String?
        var currency: String?
    }

    private struct ListeSessions: Decodable {
        var data: [Session]
        var hasMore: Bool
    }

    private struct Enveloppe: Decodable {
        struct Detail: Decodable { var message: String? }
        var error: Detail
    }

    private static func decoder<T: Decodable>(_ type: T.Type, _ donnees: Data) throws -> T {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        do { return try d.decode(type, from: donnees) } catch { throw ErreurStripe.reponseIllisible }
    }

    /// Sessions effectivement payées, en euros.
    static func paiementsPayes(_ sessions: [Session]) -> [PaiementStripe] {
        sessions.compactMap { s in
            guard s.paymentStatus == "paid", (s.currency ?? "eur") == "eur", let montant = s.amountTotal, montant > 0 else { return nil }
            return PaiementStripe(sessionID: s.id, centimes: montant, date: Date(timeIntervalSince1970: TimeInterval(s.created)))
        }
    }

    static func decoderSessions(_ donnees: Data) throws -> [PaiementStripe] {
        paiementsPayes(try decoder(ListeSessions.self, donnees).data)
    }

    static func erreur(code: Int, donnees: Data) -> ErreurStripe {
        let message = (try? JSONDecoder().decode(Enveloppe.self, from: donnees))?.error.message ?? ""
        switch code {
        case 401: return .cleRefusee
        case 403: return .droitManquant(message)
        default: return .reponse(code, message.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: code) : message)
        }
    }
}

extension EnvironmentValues {
    /// Service Stripe injectable (remplaçable dans les aperçus et les tests).
    @Entry var serviceStripe: any ServiceStripe = ClientStripe()
}

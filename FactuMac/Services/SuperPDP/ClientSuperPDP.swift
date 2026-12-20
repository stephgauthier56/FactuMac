import Foundation
import SwiftUI

/// Identifiants d'une application Super PDP (OAuth 2.1, « client credentials »).
struct IdentifiantsSuperPDP: Codable, Equatable, Sendable {
    var clientID: String
    var secret: String
}

/// Entreprise rattachée aux identifiants (`GET /companies/me`).
struct EntrepriseSuperPDP: Equatable, Sendable {
    var id: Int
    var nom: String
    /// SIREN, ou un numéro fictif en bac à sable.
    var numero: String
    var estBacASable: Bool
}

/// Ligne de l'annuaire des plateformes agréées (`GET /french_directory/entries`).
struct EntreeAnnuaire: Equatable, Sendable {
    /// Adresse sans le schéma : « 123456789 », « 123456789_12345678900012 », « 123456789_suffixe »…
    var adresse: String
    var nom: String
    var estActive: Bool
}

/// Statut du cycle de vie d'une facture (`invoice_events`).
struct EvenementSuperPDP: Equatable, Sendable {
    var id: Int
    var factureID: Int
    var code: String
    var texte: String
    var date: Date
}

/// Facture fournisseur reçue par la plateforme, avec ses données principales (EN 16931).
struct FactureRecue: Equatable, Sendable {
    var id: Int
    var numero: String
    var fournisseur: String
    var date: Date?
    var montant: Decimal
    var tva: Decimal
    var designation: String
}

struct PageSuperPDP<T: Sendable>: Sendable {
    var elements: [T]
    var suite: Bool
}

enum ErreurSuperPDP: LocalizedError, Equatable {
    case identifiantsAbsents
    case identifiantsRefuses
    case entrepriseNonVerifiee
    case bacASableAttendu
    case productionAttendue
    case refus(String)
    /// Le compte Super PDP est rattaché à un autre SIREN que Mon entreprise ; SIRET proposé en démonstration.
    case sirenDifferent(compte: String, entreprise: String, siretPropose: String?)
    case reponse(Int, String)
    case reponseIllisible

    var errorDescription: String? {
        switch self {
        case .identifiantsAbsents: "Aucune application Super PDP n'est enregistrée pour cette base."
        case .identifiantsRefuses: "Super PDP refuse ces identifiants : vérifiez l'identifiant client et le secret de l'application."
        case .entrepriseNonVerifiee: "Super PDP n'a pas encore vérifié votre entreprise (identité et SIREN). Terminez la vérification dans votre compte Super PDP."
        case .bacASableAttendu: "La base de démonstration n'accepte qu'une application du bac à sable Super PDP, pour qu'aucune vraie facture ne parte."
        case .productionAttendue: "Ces identifiants sont ceux du bac à sable : dans une vraie base, utilisez une application de votre compte Super PDP réel."
        case .refus(let message): "Super PDP refuse la facture : \(message)"
        case .sirenDifferent(let compte, let entreprise, let siret):
            "Ce compte Super PDP est rattaché au SIREN \(compte), mais Mon entreprise indique \(entreprise.isEmpty ? "aucun SIRET" : "le SIREN \(entreprise)") : toutes les factures seraient refusées."
                + (siret.map { " Dans cette base de démonstration, mettez le SIRET \($0) dans Mon entreprise, puis recommencez." }
                   ?? " Corrigez le SIRET dans Mon entreprise ou utilisez l'application du bon compte.")
        case .reponse(let code, let message): "Super PDP a répondu avec une erreur (\(code)) : \(message)"
        case .reponseIllisible: "La réponse de Super PDP est illisible."
        }
    }
}

/// Accès à l'API de Super PDP, remplaçable dans les tests.
protocol ServiceSuperPDP: Sendable {
    func entreprise(_ id: IdentifiantsSuperPDP) async throws -> EntrepriseSuperPDP
    func annuaire(_ id: IdentifiantsSuperPDP, siren: String) async throws -> [EntreeAnnuaire]
    /// Dépose une facture Factur-X ; rend son identifiant chez Super PDP et ses premiers statuts.
    func deposer(_ id: IdentifiantsSuperPDP, pdf: Data, reference: String) async throws -> (Int, [EvenementSuperPDP])
    /// Facture émise déjà déposée sous cette référence (réponse perdue lors d'un envoi précédent).
    func chercherEmise(_ id: IdentifiantsSuperPDP, reference: String) async throws -> Int?
    func evenements(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<EvenementSuperPDP>
    /// Statut « Encaissée » (fr:212) pour un montant reçu, hors TVA (franchise).
    func declarerEncaissement(_ id: IdentifiantsSuperPDP, facture: Int, montant: Decimal, date: Date) async throws
    func facturesRecues(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<FactureRecue>
    /// Version lisible (PDF Factur-X) d'une facture reçue.
    func pdf(_ id: IdentifiantsSuperPDP, facture: Int) async throws -> Data
}

/// Client de l'API REST de Super PDP (https://api.superpdp.tech/v1.beta), sans bibliothèque tierce.
final class ClientSuperPDP: ServiceSuperPDP, @unchecked Sendable {
    static let urlBase = URL(string: "https://api.superpdp.tech/")!
    private let session: URLSession
    private let jetons = JetonsSuperPDP()

    init(session: URLSession = .shared) { self.session = session }

    func entreprise(_ id: IdentifiantsSuperPDP) async throws -> EntrepriseSuperPDP {
        let donnees: Data
        do {
            donnees = try await requete(id, "v1.beta/companies/me")
        } catch ErreurSuperPDP.reponse(403, _) {
            throw ErreurSuperPDP.entrepriseNonVerifiee
        }
        let e = try Self.decoder(EntrepriseAPI.self, donnees)
        return EntrepriseSuperPDP(id: e.id, nom: e.formalName, numero: e.number, estBacASable: e.env != "production")
    }

    func annuaire(_ id: IdentifiantsSuperPDP, siren: String) async throws -> [EntreeAnnuaire] {
        let donnees = try await requete(id, "v1.beta/french_directory/entries", parametres: [("number", siren)])
        return try Self.decoder(Liste<Annuaire>.self, donnees).data.map {
            EntreeAnnuaire(adresse: AnnuaireFacturation.normaliser($0.identifier), nom: $0.company?.formalName ?? "",
                           estActive: $0.isActive ?? true)
        }
    }

    func deposer(_ id: IdentifiantsSuperPDP, pdf: Data, reference: String) async throws -> (Int, [EvenementSuperPDP]) {
        let donnees = try await requete(id, "v1.beta/invoices", parametres: [("external_id", reference)],
                                        methode: "POST", corps: pdf, type: "application/pdf")
        let f = try Self.decoder(FactureAPI.self, donnees)
        return (f.id, (f.events ?? []).map(\.evenement))
    }

    func chercherEmise(_ id: IdentifiantsSuperPDP, reference: String) async throws -> Int? {
        let donnees = try await requete(id, "v1.beta/invoices",
                                        parametres: [("direction", "out"), ("order", "desc"), ("limit", "200")])
        return try Self.decoder(Liste<FactureAPI>.self, donnees).data.first { $0.externalId == reference }?.id
    }

    func evenements(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<EvenementSuperPDP> {
        var p = [("limit", "200")]
        if apres > 0 { p.append(("starting_after_id", String(apres))) }
        let page = try Self.decoder(Liste<EvenementAPI>.self, try await requete(id, "v1.beta/invoice_events", parametres: p))
        return PageSuperPDP(elements: page.data.map(\.evenement), suite: page.hasAfter ?? false)
    }

    func declarerEncaissement(_ id: IdentifiantsSuperPDP, facture: Int, montant: Decimal, date: Date) async throws {
        let corps = try JSONSerialization.data(withJSONObject: Self.corpsEncaissement(facture: facture, montant: montant, date: date))
        _ = try await requete(id, "v1.beta/invoice_events", methode: "POST", corps: corps, type: "application/json")
    }

    func facturesRecues(_ id: IdentifiantsSuperPDP, apres: Int) async throws -> PageSuperPDP<FactureRecue> {
        var p = [("direction", "in"), ("limit", "100"), ("expand[]", "en_invoice")]
        if apres > 0 { p.append(("starting_after_id", String(apres))) }
        let page = try Self.decoder(Liste<FactureAPI>.self, try await requete(id, "v1.beta/invoices", parametres: p))
        return PageSuperPDP(elements: page.data.map(\.recue), suite: page.hasAfter ?? false)
    }

    func pdf(_ id: IdentifiantsSuperPDP, facture: Int) async throws -> Data {
        try await requete(id, "v1.beta/invoices/\(facture)", parametres: [("format", "factur-x")], accepte: "application/pdf")
    }

    // MARK: - Corps et décodage (testables)

    /// Statut « Encaissée » : montant reçu au taux de 0 % (franchise en base de TVA).
    static func corpsEncaissement(facture: Int, montant: Decimal, date: Date) -> [String: Any] {
        ["invoice_id": facture, "status_code": "fr:212",
         "details": [["reported_data": [["type_code": "MEN", "amount": FacturXML.montant(montant), "currency_code": "EUR",
                                          "value_percent": "0.00", "date": jour(date)]]]]]
    }

    static func jour(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func decoder<T: Decodable>(_ type: T.Type, _ donnees: Data) throws -> T {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        do { return try d.decode(type, from: donnees) } catch { throw ErreurSuperPDP.reponseIllisible }
    }

    static func date(_ texte: String?) -> Date? {
        guard let texte else { return nil }
        if let d = try? Date(texte, strategy: .iso8601) { return d }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: texte) { return d }
        let j = DateFormatter()
        j.locale = Locale(identifier: "en_US_POSIX")
        j.dateFormat = "yyyy-MM-dd"
        return j.date(from: String(texte.prefix(10)))
    }

    static func montant(_ texte: String?) -> Decimal? {
        guard let texte, !texte.isEmpty else { return nil }
        return Decimal(string: texte, locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: - Requêtes

    private func requete(_ id: IdentifiantsSuperPDP, _ chemin: String, parametres: [(String, String)] = [],
                         methode: String = "GET", corps: Data? = nil, type: String? = nil,
                         accepte: String = "application/json", nouvelEssai: Bool = true) async throws -> Data {
        var composants = URLComponents(url: Self.urlBase.appending(path: chemin), resolvingAgainstBaseURL: false)!
        if !parametres.isEmpty { composants.queryItems = parametres.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var r = URLRequest(url: composants.url!)
        r.httpMethod = methode
        r.timeoutInterval = 60
        r.setValue("Bearer \(try await jeton(id))", forHTTPHeaderField: "Authorization")
        r.setValue(accepte, forHTTPHeaderField: "Accept")
        if let type { r.setValue(type, forHTTPHeaderField: "Content-Type") }
        r.httpBody = corps
        let (donnees, reponse) = try await session.data(for: r)
        let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && nouvelEssai {
            await jetons.oublier(id.clientID)
            return try await requete(id, chemin, parametres: parametres, methode: methode, corps: corps, type: type,
                                     accepte: accepte, nouvelEssai: false)
        }
        guard (200..<300).contains(code) else { throw Self.erreur(code: code, donnees: donnees) }
        return donnees
    }

    static func erreur(code: Int, donnees: Data) -> ErreurSuperPDP {
        let ko = try? decoder(ErreurAPI.self, donnees)
        let message = ko?.message ?? String(data: donnees.prefix(300), encoding: .utf8) ?? ""
        if code == 401 { return .identifiantsRefuses }
        return .reponse(code, message)
    }

    private func jeton(_ id: IdentifiantsSuperPDP) async throws -> String {
        if let j = await jetons.valide(id.clientID) { return j }
        var r = URLRequest(url: Self.urlBase.appending(path: "oauth2/token"))
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.httpBody = Data(ClientStripe.encoder([("grant_type", "client_credentials"), ("client_id", id.clientID),
                                                ("client_secret", id.secret)]).utf8)
        let (donnees, reponse) = try await session.data(for: r)
        let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw (400..<500).contains(code) ? ErreurSuperPDP.identifiantsRefuses : Self.erreur(code: code, donnees: donnees)
        }
        let j = try Self.decoder(Jeton.self, donnees)
        await jetons.ranger(id.clientID, j.accessToken, duree: Double(j.expiresIn ?? 1800))
        return j.accessToken
    }

    // MARK: - Réponses de l'API

    private struct Jeton: Decodable { var accessToken: String; var expiresIn: Int? }
    private struct ErreurAPI: Decodable { var message: String? }
    private struct Liste<T: Decodable>: Decodable { var data: [T]; var hasAfter: Bool? }
    private struct EntrepriseAPI: Decodable { var id: Int; var formalName: String; var number: String; var env: String }
    private struct Societe: Decodable { var formalName: String? }
    private struct Annuaire: Decodable { var identifier: String; var isActive: Bool?; var company: Societe? }

    private struct EvenementAPI: Decodable {
        var id: Int
        var invoiceId: Int
        var statusCode: String
        var statusText: String?
        var createdAt: String?
        var evenement: EvenementSuperPDP {
            EvenementSuperPDP(id: id, factureID: invoiceId, code: statusCode, texte: statusText ?? "",
                              date: ClientSuperPDP.date(createdAt) ?? Date())
        }
    }

    private struct Partie: Decodable { var name: String? }
    private struct MontantAPI: Decodable { var value: String? }
    private struct Totaux: Decodable {
        var amountDueForPayment: String?
        var totalWithVat: String?
        var totalVatAmount: MontantAPI?
    }
    private struct ArticleAPI: Decodable { var name: String? }
    private struct LigneAPI: Decodable { var itemInformation: ArticleAPI? }
    private struct EN16931: Decodable {
        var number: String?
        var issueDate: String?
        var seller: Partie?
        var totals: Totaux?
        var lines: [LigneAPI]?
    }

    private struct FactureAPI: Decodable {
        var id: Int
        var externalId: String?
        var createdAt: String?
        var enInvoice: EN16931?
        var events: [EvenementAPI]?

        var recue: FactureRecue {
            let t = enInvoice?.totals
            let montant = ClientSuperPDP.montant(t?.totalWithVat) ?? ClientSuperPDP.montant(t?.amountDueForPayment) ?? 0
            let noms = (enInvoice?.lines ?? []).compactMap { $0.itemInformation?.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let designation = noms.isEmpty ? "" : (noms.count == 1 ? noms[0] : "\(noms[0]) (+ \(noms.count - 1))")
            return FactureRecue(id: id, numero: enInvoice?.number ?? "", fournisseur: enInvoice?.seller?.name ?? "",
                                date: ClientSuperPDP.date(enInvoice?.issueDate) ?? ClientSuperPDP.date(createdAt),
                                montant: montant, tva: ClientSuperPDP.montant(t?.totalVatAmount?.value) ?? 0,
                                designation: designation)
        }
    }
}

/// Jetons d'accès gardés en mémoire jusqu'à une minute avant leur expiration.
private actor JetonsSuperPDP {
    private var jetons: [String: (String, Date)] = [:]
    func valide(_ client: String) -> String? {
        guard let (j, fin) = jetons[client], fin > Date().addingTimeInterval(60) else { return nil }
        return j
    }
    func ranger(_ client: String, _ jeton: String, duree: Double) { jetons[client] = (jeton, Date().addingTimeInterval(duree)) }
    func oublier(_ client: String) { jetons[client] = nil }
}

/// Adresses de facturation électronique (annuaire, schéma 0225).
enum AnnuaireFacturation {
    /// Retire le schéma (« 0225: ») et les espaces.
    static func normaliser(_ adresse: String) -> String {
        var a = adresse.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "")
        if a.hasPrefix("0225:") { a.removeFirst(5) }
        return a
    }

    /// Premier SIRET valide (clé de contrôle) pour un SIREN, y compris un SIREN fictif du bac à sable.
    static func siretValide(pour siren: String) -> String? {
        guard siren.count == 9, siren.allSatisfy(\.isNumber) else { return nil }
        for nic in 1...99_999 {
            let siret = siren + String(format: "%05d", nic)
            if IdentifiantsEntreprise.estSIRETValide(siret) { return siret }
        }
        return nil
    }

    /// Adresse à retenir pour un client : celle de son SIRET, sinon celle du SIREN seul, sinon la seule active.
    static func choisir(_ entrees: [EntreeAnnuaire], siret: String) -> String? {
        let actives = entrees.filter(\.estActive)
        let siren = String(siret.prefix(9))
        if siret.count == 14, let e = actives.first(where: { $0.adresse == "\(siren)_\(siret)" }) { return e.adresse }
        if let e = actives.first(where: { $0.adresse == siren }) { return e.adresse }
        return actives.count == 1 ? actives[0].adresse : nil
    }
}

extension EnvironmentValues {
    @Entry var serviceSuperPDP: any ServiceSuperPDP = ClientSuperPDP()
}

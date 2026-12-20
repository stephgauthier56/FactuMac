import Foundation
import SwiftData

/// Où en est une facture vis-à-vis de la plateforme agréée.
enum EtatTransmission: String, Codable {
    /// Particulier, client étranger, facture émise avant le réglage : rien à transmettre.
    case nonConcernee
    case aTransmettre
    /// Déposée chez Super PDP, qui l'achemine vers la plateforme du client.
    case deposee
    /// Refusée au contrôle (format, adresse du client inconnue…).
    case rejetee

    var libelle: String {
        switch self {
        case .nonConcernee: "Non transmise"
        case .aTransmettre: "En attente d'envoi"
        case .deposee: "Transmise"
        case .rejetee: "Rejetée"
        }
    }
}

/// Envoi des factures à Super PDP, suivi de leurs statuts, statut « Encaissée » et réception des factures fournisseurs.
/// Tout se fait sans fenêtre : au lancement, au retour dans l'app, après une émission.
@MainActor
enum Transmission {
    /// Dernier élément lu de chaque liste de Super PDP, pour ne relire que les nouveautés.
    struct Curseurs: Codable, Equatable {
        var evenements = 0
        var recues = 0
    }

    struct Rapport: Equatable {
        var deposees = 0
        var rejetees = 0
        var encaissements = 0
        var recues = 0
        var curseurs = Curseurs()
        var avertissements: [String] = []
        /// Synchronisation interrompue (identifiants refusés, panne) ; le reste sera repris la fois suivante.
        var erreur: String?
    }

    /// Facture à transmettre : émise, au format Factur-X, pour une entreprise française (B2B).
    /// Les ventes aux particuliers relèvent de l'e-reporting, pas de la facture électronique.
    static func concernee(_ f: Facture) -> Bool {
        guard f.estEmise, let pdf = f.pdf, FacturX.estFacturX(pdf), let c = Coordonnees.decode(f.clientFige) else { return false }
        return c.estProfessionnel && c.siren.count == 9 && c.adressePostale.codePays == "FR"
    }

    /// Met la facture dans la file d'envoi si elle est concernée.
    static func mettreEnFile(_ f: Facture) {
        guard f.transmission == .nonConcernee || f.transmission == .rejetee, concernee(f) else { return }
        f.transmission = .aTransmettre
        f.transmissionMessage = ""
    }

    /// Libellé d'un statut du cycle de vie (norme XP Z12-012).
    static func libelle(_ code: String) -> String {
        switch code {
        case "fr:200": "Déposée"
        case "fr:201": "Émise par la plateforme"
        case "fr:202": "Reçue par la plateforme du client"
        case "fr:203": "Mise à disposition du client"
        case "fr:204": "Prise en charge par le client"
        case "fr:205": "Approuvée"
        case "fr:206": "Approuvée partiellement"
        case "fr:207": "En litige"
        case "fr:208": "Suspendue"
        case "fr:209": "Complétée"
        case "fr:210": "Refusée par le client"
        case "fr:211": "Paiement transmis"
        case "fr:212": "Encaissée"
        case "fr:213", "fr:501", "api:invalid", "api:rejected": "Rejetée"
        default: code
        }
    }

    static func estRejet(_ code: String) -> Bool { ["fr:213", "fr:501", "api:invalid", "api:rejected"].contains(code) }

    /// Applique un statut à la facture ; rend un avertissement à montrer s'il demande une action.
    @discardableResult
    static func appliquer(_ e: EvenementSuperPDP, a f: Facture) -> String? {
        let numero = f.numero ?? ""
        if estRejet(e.code) {
            f.transmission = .rejetee
            f.transmissionStatut = e.code
            f.transmissionMessage = e.texte.isEmpty ? "Rejetée" : e.texte
            return "La facture \(numero) a été rejetée par la plateforme : \(f.transmissionMessage)"
        }
        // Les étapes techniques (api:…, ppf:…) ne changent pas le statut affiché.
        guard e.code.hasPrefix("fr:") else { return nil }
        // « Encaissée » est notre propre déclaration : elle ne remplace pas le statut donné par le client.
        if e.code == "fr:212" && !f.transmissionStatut.isEmpty { return nil }
        f.transmissionStatut = e.code
        f.transmissionMessage = e.texte
        switch e.code {
        case "fr:207", "fr:208", "fr:210":
            let motif = e.texte.isEmpty ? "" : " : \(e.texte)"
            return "Facture \(numero) : \(libelle(e.code).lowercased())\(motif)."
        default:
            return nil
        }
    }

    static func synchroniser(factures: [Facture], achats: [Achat], contexte: ModelContext,
                             identifiants id: IdentifiantsSuperPDP, service: any ServiceSuperPDP,
                             curseurs: Curseurs) async -> Rapport {
        var r = Rapport(curseurs: curseurs)
        do {
            try await deposer(factures, contexte: contexte, id: id, service: service, rapport: &r)
            try await suivre(factures, contexte: contexte, id: id, service: service, rapport: &r)
            try await declarerEncaissements(factures, contexte: contexte, id: id, service: service, rapport: &r)
            try await recevoir(achats, contexte: contexte, id: id, service: service, rapport: &r)
        } catch is URLError {
            // Hors connexion : on reprendra plus tard, sans alerte.
        } catch {
            r.erreur = error.localizedDescription
        }
        try? contexte.save()
        return r
    }

    // MARK: - Étapes

    private static func deposer(_ factures: [Facture], contexte: ModelContext, id: IdentifiantsSuperPDP,
                                service: any ServiceSuperPDP, rapport r: inout Rapport) async throws {
        let file = factures.filter { $0.transmission == .aTransmettre }.sorted { ($0.numero ?? "") < ($1.numero ?? "") }
        for f in file {
            guard let pdf = f.pdf, let reference = f.numero else { continue }
            do {
                let (identifiant, evenements) = try await service.deposer(id, pdf: pdf, reference: reference)
                f.transmissionID = identifiant
                f.transmission = .deposee
                f.transmissionDate = Date()
                f.transmissionStatut = ""
                f.transmissionMessage = ""
                for e in evenements { if let a = appliquer(e, a: f) { r.avertissements.append(a) } }
                if f.transmission == .rejetee { r.rejetees += 1 } else { r.deposees += 1 }
            } catch ErreurSuperPDP.reponse(let code, let message) where (400..<500).contains(code) && code != 429 {
                // Déjà déposée lors d'un envoi dont la réponse s'est perdue ?
                if let existante = try await service.chercherEmise(id, reference: reference) {
                    f.transmissionID = existante
                    f.transmission = .deposee
                    f.transmissionDate = Date()
                    r.deposees += 1
                } else {
                    f.transmission = .rejetee
                    f.transmissionMessage = message
                    r.rejetees += 1
                    r.avertissements.append("La facture \(reference) n'a pas été acceptée par Super PDP : \(message)")
                }
            }
            try contexte.save()
        }
    }

    private static func suivre(_ factures: [Facture], contexte: ModelContext, id: IdentifiantsSuperPDP,
                               service: any ServiceSuperPDP, rapport r: inout Rapport) async throws {
        let parID = Dictionary(factures.filter { $0.transmissionID > 0 }.map { ($0.transmissionID, $0) },
                               uniquingKeysWith: { a, _ in a })
        var suite = true
        while suite {
            let page = try await service.evenements(id, apres: r.curseurs.evenements)
            for e in page.elements {
                if let f = parID[e.factureID], let a = appliquer(e, a: f) { r.avertissements.append(a) }
                r.curseurs.evenements = max(r.curseurs.evenements, e.id)
            }
            suite = page.suite && !page.elements.isEmpty
        }
        try contexte.save()
    }

    /// Statut « Encaissée » pour l'argent reçu depuis la dernière déclaration (prestations de services).
    private static func declarerEncaissements(_ factures: [Facture], contexte: ModelContext, id: IdentifiantsSuperPDP,
                                              service: any ServiceSuperPDP, rapport r: inout Rapport) async throws {
        for f in factures where f.transmission == .deposee && f.type != .avoir && f.transmissionID > 0 {
            let encaisse = f.montantEncaisse
            guard encaisse > f.encaissementDeclare else { continue }
            let date = f.paiements.map(\.date).max() ?? Date()
            do {
                try await service.declarerEncaissement(id, facture: f.transmissionID, montant: encaisse - f.encaissementDeclare, date: date)
                r.encaissements += 1
            } catch ErreurSuperPDP.reponse(let code, let message) where (400..<500).contains(code) && code != 429 {
                r.avertissements.append("Le paiement de la facture \(f.numero ?? "") n'a pas pu être déclaré à Super PDP : \(message)")
            }
            // Déclaré, ou refusé pour de bon : on ne le renvoie pas à chaque ouverture.
            f.encaissementDeclare = encaisse
            try contexte.save()
        }
    }

    private static func recevoir(_ achats: [Achat], contexte: ModelContext, id: IdentifiantsSuperPDP,
                                 service: any ServiceSuperPDP, rapport r: inout Rapport) async throws {
        var connues = Set(achats.map(\.superpdpID).filter { $0 > 0 })
        var suite = true
        while suite {
            let page = try await service.facturesRecues(id, apres: r.curseurs.recues)
            for recue in page.elements {
                if !connues.contains(recue.id) {
                    let pdf = try? await service.pdf(id, facture: recue.id)
                    contexte.insert(achat(depuis: recue, pdf: pdf))
                    connues.insert(recue.id)
                    r.recues += 1
                }
                r.curseurs.recues = max(r.curseurs.recues, recue.id)
            }
            suite = page.suite && !page.elements.isEmpty
            try contexte.save()
        }
    }

    /// Achat créé pour une facture fournisseur reçue : catégorie et destination restent à vérifier.
    static func achat(depuis recue: FactureRecue, pdf: Data?) -> Achat {
        let designation = recue.designation.isEmpty ? "Facture \(recue.numero)" : recue.designation
        let a = Achat(date: recue.date ?? Date(), fournisseur: recue.fournisseur, designation: designation, montant: recue.montant)
        a.numeroFacture = recue.numero
        a.tva = recue.tva
        a.reglement = .virement
        a.superpdpID = recue.id
        a.aVerifier = true
        a.notes = "Facture électronique reçue par Super PDP le \(ContenuDocument.date(Date()))."
        if let pdf {
            a.justificatif = pdf
            let nom = [recue.fournisseur, recue.numero].filter { !$0.isEmpty }.joined(separator: " ")
            a.nomJustificatif = (nom.isEmpty ? "Facture Super PDP \(recue.id)" : nom)
                .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".pdf"
        }
        return a
    }
}

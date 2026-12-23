import Foundation
import SwiftData

/// Rapprochement entre un relevé bancaire et les factures à encaisser.
/// Rien n'est enregistré sans validation : ce sont des propositions.
enum Rapprochement {
    enum Avis: Equatable {
        /// Numéro de facture dans le libellé, ou montant exact et nom du client.
        case sur
        /// Montant exact seulement, ou plusieurs factures possibles.
        case aVerifier
        /// Cette opération, ou un encaissement du même montant à quelques jours près, est déjà enregistrée.
        case dejaPointe
        case versementStripe
        /// Le libellé désigne une facture, mais la somme dépasse ce qu'il reste à payer.
        case depasse
        case inconnu

        var libelle: String {
            switch self {
            case .sur: "Reconnu"
            case .aVerifier: "À vérifier"
            case .dejaPointe: "Déjà pointé"
            case .versementStripe: "Versement Stripe"
            case .depasse: "Plus que le reste dû"
            case .inconnu: "Pas de facture"
            }
        }
    }

    struct Proposition: Identifiable {
        let operation: OperationBancaire
        let facture: Facture?
        let avis: Avis

        var id: String { operation.id }
    }

    /// Écart toléré, en jours, entre un encaissement saisi à la main et la date de la banque.
    static let toleranceJours = 5

    static func propositions(_ operations: [OperationBancaire], factures: [Facture], paiements: [Paiement],
                             calendrier: Calendar = .current) -> [Proposition] {
        let aEncaisser = Facture.aEncaisser(factures)
        var reste = Dictionary(uniqueKeysWithValues: aEncaisser.map { (ObjectIdentifier($0), $0.resteDu) })
        var libres = paiements.filter { !$0.estAnnule && !$0.estAnnulation && $0.montant > 0 }
        var avis: [String: Proposition] = [:]

        func noter(_ o: OperationBancaire, _ f: Facture?, _ a: Avis) {
            avis[o.id] = Proposition(operation: o, facture: f, avis: a)
            if let f, a == .sur || a == .aVerifier { reste[ObjectIdentifier(f), default: 0] -= o.montant }
        }
        // Chaque étape traite les opérations les plus anciennes d'abord : elles règlent les factures les plus anciennes.
        func etape(_ traiter: (OperationBancaire) -> Void) {
            for o in operations.sorted(by: { ($0.date, $0.id) < ($1.date, $1.id) }) where avis[o.id] == nil { traiter(o) }
        }

        etape { o in
            if let i = libres.firstIndex(where: { $0.identifiantBancaire == o.identifiant }) {
                noter(o, libres.remove(at: i).facture, .dejaPointe)
            } else if o.estVersementStripe {
                noter(o, nil, .versementStripe)
            }
        }
        // Encaissement saisi à la main, ou importé depuis un relevé d'un autre format.
        etape { o in
            let source = o.identifiant.prefix(4)
            if let i = libres.firstIndex(where: { p in
                p.montant == o.montant && p.mode != .carte && !p.identifiantBancaire.hasPrefix(source)
                    && abs(calendrier.dateComponents([.day], from: calendrier.startOfDay(for: p.date), to: o.date).day ?? 99) <= toleranceJours
            }) {
                noter(o, libres.remove(at: i).facture, .dejaPointe)
            }
        }
        etape { o in
            guard let f = aEncaisser.first(where: { contient(o.libelle, numero: $0.numero) }) else { return }
            noter(o, f, o.montant <= reste[ObjectIdentifier(f), default: 0] ? .sur : .depasse)
        }
        etape { o in
            let memeClient = aEncaisser.filter { reste[ObjectIdentifier($0)] == o.montant && nomme(o.libelle, client: $0.nomClient) }
            guard let f = memeClient.first else { return }
            // Plusieurs mensualités identiques du même client : la plus ancienne, à confirmer.
            noter(o, f, memeClient.count == 1 ? .sur : .aVerifier)
        }
        etape { o in
            if let f = aEncaisser.first(where: { reste[ObjectIdentifier($0)] == o.montant }) { noter(o, f, .aVerifier) }
        }
        return operations.map { avis[$0.id] ?? Proposition(operation: $0, facture: nil, avis: .inconnu) }
    }

    /// Le libellé cite le numéro de la facture, quels que soient les tirets et les espaces (« F 2026 0012 »).
    static func contient(_ libelle: String, numero: String?) -> Bool {
        guard let numero, !numero.isEmpty else { return false }
        let l = ReleveBancaire.normaliser(libelle).replacingOccurrences(of: " ", with: "")
        let n = ReleveBancaire.normaliser(numero).replacingOccurrences(of: " ", with: "")
        guard let r = l.range(of: n) else { return false }
        return r.upperBound == l.endIndex || !l[r.upperBound].isNumber
    }

    private static let motsCourants: Set<String> = [
        "SARL", "EURL", "SASU", "SOCIETE", "ENTREPRISE", "ASSOCIATION", "CABINET", "GROUPE", "FRANCE", "MADAME", "MONSIEUR", "VIREMENT",
    ]

    /// Un mot distinctif du nom du client figure dans le libellé.
    static func nomme(_ libelle: String, client: String) -> Bool {
        let mots = Set(ReleveBancaire.normaliser(libelle).split(separator: " ").map(String.init))
        return ReleveBancaire.normaliser(client).split(separator: " ").map(String.init)
            .contains { $0.count >= 4 && !motsCourants.contains($0) && mots.contains($0) }
    }

    struct Choix {
        let operation: OperationBancaire
        let facture: Facture
        let mode: ModePaiement
    }

    struct Bilan {
        var encaissements: [Paiement] = []
        var erreurs: [String] = []
    }

    /// Enregistre les encaissements choisis, à la date de la banque. Un refus n'empêche pas les autres.
    static func pointer(_ choix: [Choix], contexte: ModelContext) -> Bilan {
        var bilan = Bilan()
        for c in choix.sorted(by: { $0.operation.date < $1.operation.date }) {
            do {
                bilan.encaissements.append(
                    try Encaissement.enregistrer(c.operation.montant, sur: c.facture, le: c.operation.date, mode: c.mode,
                                                 reference: String(c.operation.libelle.prefix(140)),
                                                 identifiantBancaire: c.operation.identifiant, contexte: contexte))
            } catch {
                bilan.erreurs.append("\(c.facture.numero ?? "") · \(Montant.texte(c.operation.montant)) : \(error.localizedDescription)")
            }
        }
        return bilan
    }
}

import Foundation
import UserNotifications

/// Un rappel à afficher par macOS, même si FactuMac est fermé.
struct Rappel: Equatable {
    let identifiant: String
    let date: Date
    let titre: String
    let texte: String
}

/// Rappels programmés dans le centre de notifications : relances à faire et factures récurrentes à vérifier.
/// FactuMac ne fait que rappeler : aucun e-mail ne part tout seul.
enum Rappels {
    /// Réglage de l'app (toutes bases confondues), désactivé par défaut : macOS demande alors l'autorisation.
    static let preference = "rappelsNotifications"
    static let prefixe = "factumac.rappel."
    static let heure = 9
    /// Nombre de rappels gardés d'avance, les plus proches d'abord.
    static let maximum = 40

    static func prefixe(base: UUID) -> String { "\(prefixe)\(base.uuidString)." }

    /// Rappels à venir d'une base, du plus proche au plus lointain.
    static func plan(factures: [Facture], recurrences: [FactureRecurrente], regles: ReglesRelance, base: UUID,
                     maintenant: Date = Date(), calendrier: Calendar = .current) -> [Rappel] {
        func moment(_ jour: Date) -> Date? { calendrier.date(bySettingHour: heure, minute: 0, second: 0, of: jour) }
        var liste: [Rappel] = []
        for f in factures {
            guard let jour = f.prochaineRelance(regles, calendrier: calendrier), let date = moment(jour), date > maintenant else { continue }
            liste.append(Rappel(identifiant: prefixe(base: base) + "facture." + (f.numero ?? ""), date: date,
                                titre: f.relances.isEmpty ? "Facture en retard de paiement" : "Nouvelle relance à faire",
                                texte: "\(f.numero ?? "") · \(f.nomClient) · \(Montant.texte(f.resteDu)). Ouvre FactuMac pour préparer la relance."))
        }
        for r in recurrences where r.active && !r.estTerminee {
            guard let date = moment(r.prochaineDate), date > maintenant else { continue }
            let nom = r.client?.nomAffiche ?? "Sans client"
            liste.append(Rappel(identifiant: prefixe(base: base) + "recurrence.\(Int(r.dateCreation.timeIntervalSince1970 * 1000))", date: date,
                                titre: "Facture récurrente à vérifier",
                                texte: "\(nom) · \(r.objet.isEmpty ? Montant.texte(r.totaux.netAPayer) : r.objet). Ouvre FactuMac pour la relire et l'émettre."))
        }
        return Array(liste.sorted { ($0.date, $0.identifiant) < ($1.date, $1.identifiant) }.prefix(maximum))
    }

    /// Demande l'autorisation à macOS ; faux si elle est refusée.
    static func autoriser() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Remplace les rappels de la base par ceux du plan, et retire ceux des bases qui n'existent plus.
    static func programmer(_ plan: [Rappel], base: UUID, bases: [UUID]) async {
        let centre = UNUserNotificationCenter.current()
        let existants = await centre.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefixe) }
        let gardes = bases.filter { $0 != base }.map { prefixe(base: $0) }
        centre.removePendingNotificationRequests(withIdentifiers: existants.filter { id in !gardes.contains { id.hasPrefix($0) } })
        for r in plan {
            // Un plan plus récent a pris la suite.
            if Task.isCancelled { return }
            let contenu = UNMutableNotificationContent()
            contenu.title = r.titre
            contenu.body = r.texte
            contenu.sound = .default
            let composants = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
            try? await centre.add(UNNotificationRequest(identifier: r.identifiant, content: contenu,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: composants, repeats: false)))
        }
    }

    /// Retire tous les rappels de FactuMac, toutes bases confondues.
    static func toutRetirer() async {
        let centre = UNUserNotificationCenter.current()
        let ids = await centre.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefixe) }
        centre.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

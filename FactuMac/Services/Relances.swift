import Foundation

/// Rythme des relances : la première après l'échéance, puis à intervalle régulier.
struct ReglesRelance: Equatable {
    var premiere: Int
    var intervalle: Int

    static let defaut = ReglesRelance(premiere: 1, intervalle: 14)

    init(premiere: Int, intervalle: Int) {
        self.premiere = max(1, premiere)
        self.intervalle = max(1, intervalle)
    }

    init(_ entreprise: Entreprise?) {
        self = entreprise.map { ReglesRelance(premiere: $0.premiereRelanceJours, intervalle: $0.intervalleRelanceJours) } ?? .defaut
    }
}

extension Facture {
    /// Relances déjà faites, de la plus ancienne à la plus récente.
    var relances: [Date] {
        get { relancesEnregistrees.flatMap { try? JSONDecoder().decode([Date].self, from: $0) } ?? [] }
        set { relancesEnregistrees = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue.sorted()) }
    }

    /// Jour de la prochaine relance ; `nil` s'il n'y a rien à encaisser.
    func prochaineRelance(_ regles: ReglesRelance, calendrier: Calendar = .current) -> Date? {
        guard estAEncaisser else { return nil }
        let (depart, delai) = relances.last.map { ($0, regles.intervalle) } ?? (dateEcheance, regles.premiere)
        return calendrier.date(byAdding: .day, value: delai, to: calendrier.startOfDay(for: depart))
    }

    /// La facture est en retard et sa relance est due.
    func estARelancer(_ regles: ReglesRelance, au jour: Date = Date(), calendrier: Calendar = .current) -> Bool {
        guard let date = prochaineRelance(regles, calendrier: calendrier) else { return false }
        return statutReglement(au: jour) == .enRetard && date <= calendrier.startOfDay(for: jour)
    }

    /// « relancée le 3 janv. » ou « relancée 2 fois, le 17 janv. » ; `nil` si elle ne l'a jamais été.
    var resumeRelances: String? {
        let liste = relances
        guard let derniere = liste.last else { return nil }
        let date = derniere.formatted(.dateTime.day().month().locale(Locale(identifier: "fr_FR")))
        return liste.count == 1 ? "relancée le \(date)" : "relancée \(liste.count) fois, le \(date)"
    }
}

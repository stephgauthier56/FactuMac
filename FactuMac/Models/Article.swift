import Foundation
import SwiftData

/// Article du catalogue : prestation, frais ou débours réutilisable, identifié par une référence unique.
@Model
final class Article {
    /// Référence unique (comparée sans tenir compte de la casse ni des espaces).
    var reference: String = ""
    var designation: String = ""
    var typeRaw: String = TypeLigne.prestation.rawValue
    /// Catégorie d'activité ; vide : l'activité principale de l'entreprise.
    var categorieRaw: String = ""
    var unite: String = ""
    var prixUnitaire: Decimal = 0
    var notes: String = ""
    /// Un article archivé n'est plus proposé à la saisie mais reste consultable.
    var archive: Bool = false
    var dateCreation: Date = Date()

    init(reference: String = "", designation: String = "", type: TypeLigne = .prestation, unite: String = "", prixUnitaire: Decimal = 0) {
        self.reference = reference
        self.designation = designation
        self.typeRaw = type.rawValue
        self.unite = unite
        self.prixUnitaire = prixUnitaire
    }

    var type: TypeLigne {
        get { TypeLigne(rawValue: typeRaw) ?? .prestation }
        set { typeRaw = newValue.rawValue }
    }

    var categorie: CategorieActivite? {
        get { CategorieActivite(rawValue: categorieRaw) }
        set { categorieRaw = newValue?.rawValue ?? "" }
    }

    /// Vrai si le texte saisi correspond à cet article (référence ou désignation, sans casse).
    func correspond(a texte: String) -> Bool {
        let t = texte.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        return reference.localizedCaseInsensitiveContains(t) || designation.localizedCaseInsensitiveContains(t)
    }
}

enum Catalogue {
    static func normaliser(_ reference: String) -> String {
        reference.trimmingCharacters(in: .whitespaces).uppercased()
    }

    /// Problème empêchant d'enregistrer l'article, ou nil.
    static func probleme(reference: String, designation: String, pour article: Article?, parmi articles: [Article]) -> String? {
        let ref = normaliser(reference)
        if ref.isEmpty { return "La référence est obligatoire." }
        if designation.trimmingCharacters(in: .whitespaces).isEmpty { return "La désignation est obligatoire." }
        if articles.contains(where: { $0 !== article && normaliser($0.reference) == ref }) {
            return "La référence \(ref) existe déjà."
        }
        return nil
    }

    /// Prochaine référence libre de la forme PREFIXE-001.
    static func referenceSuivante(_ type: TypeLigne, parmi articles: [Article]) -> String {
        let prefixe = switch type {
        case .prestation: "PRE"
        case .frais: "FRA"
        case .debours: "DEB"
        }
        let existants = Set(articles.map { normaliser($0.reference) })
        var n = 1
        while existants.contains(String(format: "%@-%03d", prefixe, n)) { n += 1 }
        return String(format: "%@-%03d", prefixe, n)
    }

    /// Articles proposés pour un texte saisi : correspondance exacte de référence d'abord,
    /// puis début de référence ou de désignation, puis le reste.
    static func suggestions(_ texte: String, parmi articles: [Article], limite: Int = 8) -> [Article] {
        let t = texte.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        let actifs = articles.filter { !$0.archive && $0.correspond(a: t) }
        func rang(_ a: Article) -> Int {
            if normaliser(a.reference) == normaliser(t) { return 0 }
            if a.reference.lowercased().hasPrefix(t.lowercased()) { return 1 }
            if a.designation.lowercased().hasPrefix(t.lowercased()) { return 2 }
            return 3
        }
        return Array(actifs.sorted { (rang($0), $0.reference) < (rang($1), $1.reference) }.prefix(limite))
    }

    /// Article dont la référence ou la désignation est exactement le texte saisi.
    static func exact(_ texte: String, parmi articles: [Article]) -> Article? {
        let t = texte.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        return articles.first { !$0.archive && normaliser($0.reference) == normaliser(t) }
            ?? articles.first { !$0.archive && $0.designation.compare(t, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }
}

extension Ligne {
    /// Remplit la ligne avec l'article (désignation, type, unité, prix).
    func appliquer(_ article: Article) {
        referenceArticle = article.reference
        designation = article.designation
        type = article.type
        categorieRaw = article.categorieRaw
        unite = article.unite
        prixUnitaire = article.prixUnitaire
        if article.type == .debours { quantite = 1 }
    }
}

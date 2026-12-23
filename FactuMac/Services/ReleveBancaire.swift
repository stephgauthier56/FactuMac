import CryptoKit
import Foundation

/// Somme reçue sur le compte, lue dans un relevé bancaire.
struct OperationBancaire: Identifiable, Equatable {
    /// Stable d'un import à l'autre : la même opération n'est pas pointée deux fois.
    let identifiant: String
    let date: Date
    let montant: Decimal
    let libelle: String

    var id: String { identifiant }

    /// Wero est reconnu à son nom dans le libellé ; tout le reste est un virement.
    var mode: ModePaiement {
        ReleveBancaire.normaliser(libelle).split(separator: " ").contains { $0.hasPrefix("WERO") } ? .wero : .virement
    }

    /// Versement de Stripe : ses paiements sont déjà pointés facture par facture.
    var estVersementStripe: Bool {
        ReleveBancaire.normaliser(libelle).split(separator: " ").contains("STRIPE")
    }
}

/// Lecture d'un relevé exporté depuis le site de la banque, au format OFX ou CSV.
/// Seules les sommes reçues sont gardées ; le fichier n'est ni conservé ni envoyé.
enum ReleveBancaire {
    enum Erreur: LocalizedError, Equatable {
        case tropGros, illisible, colonnes, devise(String), aucuneOperation

        var errorDescription: String? {
            switch self {
            case .tropGros: "Ce fichier est trop gros pour être un relevé bancaire."
            case .illisible: "Ce fichier n'est ni un relevé OFX ni un relevé CSV. Sur le site de votre banque, choisissez l'un de ces deux formats."
            case .colonnes: "Les colonnes de ce CSV n'ont pas été reconnues : il faut une ligne de titres avec une date et un montant (ou un crédit). Essayez plutôt le format OFX."
            case .devise(let d): "Ce relevé est en \(d) : FactuMac ne pointe que des euros."
            case .aucuneOperation: "Ce relevé ne contient aucune somme reçue."
            }
        }
    }

    static let tailleMaximum = 10_000_000

    static func lire(_ url: URL) throws -> [OperationBancaire] {
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        let taille = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard taille <= tailleMaximum else { throw Erreur.tropGros }
        return try lire(Data(contentsOf: url))
    }

    static func lire(_ donnees: Data, jour: Date = Date(), calendrier: Calendar = .current) throws -> [OperationBancaire] {
        guard let texte = texte(donnees) else { throw Erreur.illisible }
        let toutes = texte.range(of: "<OFX>", options: .caseInsensitive) != nil
            ? try ofx(texte, calendrier: calendrier)
            : try csv(texte, calendrier: calendrier)
        // Les opérations « à venir » de certains relevés ne sont pas encore encaissées.
        let recues = toutes.filter { $0.montant > 0 && calendrier.startOfDay(for: $0.date) <= jour }
        guard !recues.isEmpty else { throw Erreur.aucuneOperation }
        return recues.sorted { $0.date > $1.date }
    }

    /// Les banques françaises exportent en UTF-8 ou en Windows-1252 ; quelques-unes en UTF-16.
    private static func texte(_ d: Data) -> String? {
        if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return String(data: d, encoding: .utf16) }
        guard !d.contains(0) else { return nil }
        let sansMarque = d.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d[...]
        return String(data: Data(sansMarque), encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252)
    }

    // MARK: OFX

    private static func ofx(_ texte: String, calendrier: Calendar) throws -> [OperationBancaire] {
        if let devise = champ("CURDEF", dans: texte)?.uppercased(), devise != "EUR" { throw Erreur.devise(devise) }
        // OFX 1 (SGML) ne ferme pas toujours ses balises : chaque opération va jusqu'à la suivante.
        let morceaux = decouper(texte, a: "<STMTTRN>")
        let compte = champ("ACCTID", dans: morceaux[0]) ?? ""
        var occurrences: [String: Int] = [:]
        return morceaux.dropFirst().compactMap { brut in
            let bloc = decouper(brut, a: "</STMTTRN>")[0]
            guard let montant = champ("TRNAMT", dans: bloc).flatMap(Self.montant),
                  let date = champ("DTPOSTED", dans: bloc).flatMap({ self.date(String($0.prefix(8)), format: "yyyyMMdd", calendrier: calendrier) })
            else { return nil }
            let libelle = Self.libelle([champ("NAME", dans: bloc), champ("MEMO", dans: bloc)].compactMap { $0 })
            // Certaines banques réutilisent le même FITID : la date et le montant le complètent.
            let cle = "\(compte)|\(champ("FITID", dans: bloc) ?? libelle)"
            return OperationBancaire(identifiant: identifiant("ofx", cle, date, montant, &occurrences),
                                     date: date, montant: montant, libelle: libelle)
        }
    }

    private static func decouper(_ texte: String, a balise: String) -> [String] {
        var morceaux: [String] = []
        var reste = texte[...]
        while let r = reste.range(of: balise, options: .caseInsensitive) {
            morceaux.append(String(reste[..<r.lowerBound]))
            reste = reste[r.upperBound...]
        }
        return morceaux + [String(reste)]
    }

    /// Valeur d'une balise OFX, fermée ou non.
    private static func champ(_ nom: String, dans texte: String) -> String? {
        guard let r = texte.range(of: "<\(nom)>", options: .caseInsensitive) else { return nil }
        let valeur = texte[r.upperBound...].prefix { $0 != "<" && !$0.isNewline }
        let propre = [("&lt;", "<"), ("&gt;", ">"), ("&apos;", "'"), ("&quot;", "\""), ("&nbsp;", " "), ("&amp;", "&")]
            .reduce(String(valeur)) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .trimmingCharacters(in: .whitespaces)
        return propre.isEmpty ? nil : propre
    }

    // MARK: CSV

    private struct Colonnes {
        var date: Int
        var montant: Int?
        var credit: Int?
        var devise: Int?
        var libelles: [Int]
    }

    private static func csv(_ texte: String, calendrier: Calendar) throws -> [OperationBancaire] {
        var lignes: [[String]] = []
        var colonnes: Colonnes?
        // Le bon séparateur est celui qui fait apparaître une ligne de titres.
        for separateur in [";", ",", "\t"] as [Character] {
            let essai = tableau(texte, separateur: separateur)
            if let i = essai.prefix(40).firstIndex(where: { reconnaitre($0) != nil }) {
                colonnes = reconnaitre(essai[i])
                lignes = Array(essai[(i + 1)...])
                break
            }
        }
        guard let colonnes else {
            throw texte.contains(";") || texte.contains(",") || texte.contains("\t") ? Erreur.colonnes : Erreur.illisible
        }
        var occurrences: [String: Int] = [:]
        return lignes.compactMap { ligne in
            func valeur(_ i: Int?) -> String? {
                guard let i, ligne.indices.contains(i) else { return nil }
                let v = ligne[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : v
            }
            guard let date = valeur(colonnes.date).flatMap({ self.date($0, calendrier: calendrier) }),
                  let montant = (valeur(colonnes.credit) ?? valeur(colonnes.montant)).flatMap(Self.montant) else { return nil }
            if let devise = valeur(colonnes.devise)?.uppercased(), !["EUR", "€", "EURO", "EUROS"].contains(devise) { return nil }
            let libelle = Self.libelle(colonnes.libelles.compactMap { valeur($0) })
            return OperationBancaire(identifiant: identifiant("csv", libelle, date, montant, &occurrences),
                                     date: date, montant: montant, libelle: libelle)
        }
    }

    private static func reconnaitre(_ ligne: [String]) -> Colonnes? {
        let titres = ligne.map { normaliser($0) }
        func premiere(_ mots: [String], sauf exclus: [String] = []) -> Int? {
            titres.firstIndex { t in mots.contains { t.contains($0) } && !exclus.contains { t.contains($0) } }
        }
        // La date d'opération compte, pas la date de valeur.
        guard let date = premiere(["DATE"], sauf: ["VALEUR", "VALUE"]) ?? premiere(["DATE"]) else { return nil }
        let credit = premiere(["CREDIT"], sauf: ["DATE"])
        let montant = premiere(["MONTANT", "AMOUNT"], sauf: ["DATE", "DEVISE", "FRAIS"])
        guard credit != nil || montant != nil else { return nil }
        let mots = ["LIBELLE", "LABEL", "DESCRIPTION", "DETAIL", "REFERENCE", "COMMUNICATION", "INFORMATION", "CONTREPARTIE",
                    "TIERS", "NOM", "MOTIF", "EMETTEUR"]
        let libelles = titres.indices.filter { i in
            i != date && i != credit && i != montant && mots.contains { titres[i].contains($0) } && !titres[i].contains("DATE")
        }
        return Colonnes(date: date, montant: montant, credit: credit, devise: premiere(["DEVISE", "CURRENCY"]), libelles: libelles)
    }

    /// Découpe un CSV, guillemets et retours à la ligne entre guillemets compris.
    static func tableau(_ texte: String, separateur: Character) -> [[String]] {
        var lignes: [[String]] = []
        var ligne: [String] = []
        var champ = ""
        var entreGuillemets = false
        let caracteres = Array(texte)
        var i = 0
        while i < caracteres.count {
            let c = caracteres[i]
            if entreGuillemets {
                if c != "\"" { champ.append(c) }
                else if i + 1 < caracteres.count, caracteres[i + 1] == "\"" { champ.append(c); i += 1 }
                else { entreGuillemets = false }
            } else if c == "\"" && champ.allSatisfy(\.isWhitespace) {
                champ = ""
                entreGuillemets = true
            } else if c == separateur {
                ligne.append(champ)
                champ = ""
            } else if c.isNewline {
                lignes.append(ligne + [champ])
                ligne = []
                champ = ""
            } else {
                champ.append(c)
            }
            i += 1
        }
        if !champ.isEmpty || !ligne.isEmpty { lignes.append(ligne + [champ]) }
        return lignes
    }

    // MARK: Valeurs

    /// Montant à la française (« 1 234,56 ») ou à l'anglaise (« 1,234.56 »), avec ou sans signe et symbole €.
    static func montant(_ texte: String) -> Decimal? {
        var t = texte.replacingOccurrences(of: "EUR", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .filter { !$0.isWhitespace && $0 != "'" }
        let negatif = t.hasPrefix("-")
        if negatif || t.hasPrefix("+") { t.removeFirst() }
        guard let dernier = t.lastIndex(where: { $0 == "," || $0 == "." }) else {
            return chiffres(t).map { negatif ? -$0 : $0 }
        }
        let decimales = t[t.index(after: dernier)...]
        let entiers = t[..<dernier].filter { $0 != "," && $0 != "." }
        // « 1.234 » : trois chiffres derrière un séparateur unique sont des milliers, sauf après un zéro (« 0.500 »).
        let milliers = decimales.count == 3 && entiers != "0" && !entiers.isEmpty
        let valeur = milliers ? chiffres(entiers + String(decimales)) : chiffres((entiers.isEmpty ? "0" : entiers) + "." + String(decimales))
        return valeur.map { negatif ? -$0 : $0 }
    }

    private static func chiffres(_ t: String) -> Decimal? {
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
        return Decimal(string: t, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func date(_ texte: String, calendrier: Calendar) -> Date? {
        let t = String(texte.prefix { !$0.isWhitespace && $0 != "T" }).replacingOccurrences(of: "-", with: "/").replacingOccurrences(of: ".", with: "/")
        let parties = t.split(separator: "/")
        guard parties.count == 3 else { return nil }
        let format = parties[0].count == 4 ? "yyyy/MM/dd" : parties[2].count == 2 ? "dd/MM/yy" : "dd/MM/yyyy"
        return date(t, format: format, calendrier: calendrier)
    }

    private static func date(_ texte: String, format: String, calendrier: Calendar) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendrier
        f.timeZone = calendrier.timeZone
        f.isLenient = false
        f.dateFormat = format
        return f.date(from: texte).map { calendrier.startOfDay(for: $0) }
    }

    private static func libelle(_ parties: [String]) -> String {
        var gardees: [String] = []
        for p in parties {
            let propre = p.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // Le libellé court est souvent repris au début du libellé long.
            if propre.isEmpty || gardees.contains(where: { $0.contains(propre) }) { continue }
            gardees.removeAll { propre.contains($0) }
            gardees.append(propre)
        }
        return gardees.joined(separator: " · ")
    }

    /// Empreinte de l'opération. Deux opérations identiques du même relevé sont distinguées par leur rang.
    private static func identifiant(_ source: String, _ cle: String, _ date: Date, _ montant: Decimal,
                                    _ occurrences: inout [String: Int]) -> String {
        let jour = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let base = "\(cle)|\(jour.year ?? 0)-\(jour.month ?? 0)-\(jour.day ?? 0)|\(montant)"
        occurrences[base, default: 0] += 1
        let empreinte = SHA256.hash(data: Data("\(base)|\(occurrences[base]!)".utf8))
        return source + ":" + empreinte.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Majuscules sans accents, mots séparés par une espace : « Société Émeraude-Bois » → « SOCIETE EMERAUDE BOIS ».
    static func normaliser(_ texte: String) -> String {
        texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).uppercased()
            .split { !($0.isLetter || $0.isNumber) }.joined(separator: " ")
    }
}

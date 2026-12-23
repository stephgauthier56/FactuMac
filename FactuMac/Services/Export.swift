import Foundation

/// Écriture des exports CSV : séparateur « ; » et virgule décimale, pour s'ouvrir directement dans Numbers ou Excel.
enum CSV {
    static func champ(_ s: String) -> String {
        s.contains { ";\"\n\r".contains($0) || $0 == "\r\n" } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    static func nombre(_ d: Decimal) -> String {
        Montant.arrondi(d).formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(Locale(identifier: "fr_FR")))
    }

    static func texte(_ lignes: [String]) -> String { lignes.joined(separator: "\r\n") + "\r\n" }

    /// Octets du fichier, avec la marque UTF-8 dont Excel a besoin pour les accents.
    static func donnees(_ texte: String) -> Data { Data([0xEF, 0xBB, 0xBF]) + Data(texte.utf8) }
}

extension String {
    /// Texte utilisable comme nom de fichier (« / » et « : » sont interdits).
    var nomFichierSur: String {
        replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    /// Texte échappé pour du XML, sans les caractères de contrôle interdits.
    var echappeXML: String {
        var r = ""
        for c in unicodeScalars {
            switch c {
            case "&": r += "&amp;"
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "\"": r += "&quot;"
            case "'": r += "&apos;"
            case "\n", "\t": r.unicodeScalars.append(c)
            default:
                // Caractères de contrôle interdits en XML 1.0.
                if c.value < 0x20 || c.value == 0xFFFE || c.value == 0xFFFF { continue }
                r.unicodeScalars.append(c)
            }
        }
        return r
    }
}

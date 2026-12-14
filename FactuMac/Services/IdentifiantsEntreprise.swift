import Foundation

/// Validation et mise en forme des identifiants INSEE (SIREN, SIRET) et du numéro de TVA.
enum IdentifiantsEntreprise {
    /// SIREN de La Poste : ses établissements ont une règle de clé spécifique.
    private static let sirenLaPoste = "356000000"

    /// Ne garde que les chiffres (supprime espaces, points, tirets…).
    static func chiffres(_ texte: String) -> String {
        String(texte.filter { $0.isASCII && $0.isNumber })
    }

    static func estSIRENValide(_ texte: String) -> Bool {
        let c = chiffres(texte)
        return c.count == 9 && luhn(c)
    }

    static func estSIRETValide(_ texte: String) -> Bool {
        let c = chiffres(texte)
        guard c.count == 14 else { return false }
        if luhn(c) { return true }
        if c.hasPrefix(sirenLaPoste) {
            let somme = c.compactMap(\.wholeNumberValue).reduce(0, +)
            return somme % 5 == 0
        }
        return false
    }

    /// Numéro de TVA intracommunautaire français calculé à partir du SIREN.
    static func numeroTVA(siren: String) -> String? {
        let c = chiffres(siren)
        guard c.count == 9, let n = Int(c) else { return nil }
        let cle = (12 + 3 * (n % 97)) % 97
        let cleTexte = cle < 10 ? "0\(cle)" : "\(cle)"
        return "FR" + cleTexte + c
    }

    /// « 55203253400646 » devient « 552 032 534 00646 ».
    static func formaterSIRET(_ texte: String) -> String {
        let c = chiffres(texte)
        guard c.count == 14 else { return texte }
        let a = Array(c)
        return "\(String(a[0..<3])) \(String(a[3..<6])) \(String(a[6..<9])) \(String(a[9..<14]))"
    }

    /// « 552032534 » devient « 552 032 534 ».
    static func formaterSIREN(_ texte: String) -> String {
        let c = chiffres(texte)
        guard c.count == 9 else { return texte }
        let a = Array(c)
        return "\(String(a[0..<3])) \(String(a[3..<6])) \(String(a[6..<9]))"
    }

    static func luhn(_ chiffres: String) -> Bool {
        var somme = 0
        for (index, caractere) in chiffres.reversed().enumerated() {
            guard var n = caractere.wholeNumberValue else { return false }
            if index % 2 == 1 {
                n *= 2
                if n > 9 { n -= 9 }
            }
            somme += n
        }
        return somme % 10 == 0
    }
}

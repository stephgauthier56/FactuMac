import Foundation
import SwiftData

/// Numérotation chronologique et continue des factures (F-AAAA-NNNN) et des devis (D-AAAA-NNNN).
enum Numerotation {
    static let prefixeFacture = "F"
    static let prefixeDevis = "D"

    static func serie(_ prefixe: String, date: Date) -> String {
        "\(prefixe)-\(Calendar.current.component(.year, from: date))"
    }

    static func formater(serie: String, rang: Int) -> String {
        serie + "-" + String(format: "%04d", rang)
    }

    /// Attribue le numéro suivant de la série. L'appelant enregistre le contexte
    /// (ou l'annule) en une seule fois avec le reste de l'émission.
    static func attribuer(_ prefixe: String, date: Date, contexte: ModelContext) throws -> String {
        let nom = serie(prefixe, date: date)
        let requete = FetchDescriptor<Compteur>(predicate: #Predicate { $0.serie == nom })
        let compteur: Compteur
        if let existant = try contexte.fetch(requete).first {
            compteur = existant
        } else {
            compteur = Compteur(serie: nom)
            contexte.insert(compteur)
        }
        compteur.dernier += 1
        return formater(serie: nom, rang: compteur.dernier)
    }

    /// Numéro que recevrait le prochain document de la série, sans le réserver.
    static func prochain(_ prefixe: String, date: Date, contexte: ModelContext) throws -> String {
        let nom = serie(prefixe, date: date)
        let requete = FetchDescriptor<Compteur>(predicate: #Predicate { $0.serie == nom })
        return formater(serie: nom, rang: (try contexte.fetch(requete).first?.dernier ?? 0) + 1)
    }

    /// Décompose « F-2026-0007 » en (« F-2026 », 7).
    static func decomposer(_ numero: String) -> (serie: String, rang: Int)? {
        guard let tiret = numero.lastIndex(of: "-"), let rang = Int(numero[numero.index(after: tiret)...]) else { return nil }
        return (String(numero[..<tiret]), rang)
    }

    /// Numéros manquants ou en double dans les séries données : une liste vide
    /// signifie que la numérotation est continue.
    static func anomalies(_ numeros: [String]) -> [String] {
        var parSerie: [String: [Int]] = [:]
        for numero in numeros {
            guard let (serie, rang) = decomposer(numero) else { continue }
            parSerie[serie, default: []].append(rang)
        }
        var resultat: [String] = []
        for serie in parSerie.keys.sorted() {
            let rangs = parSerie[serie]!.sorted()
            var vus = Set<Int>()
            for r in rangs where !vus.insert(r).inserted {
                resultat.append("\(formater(serie: serie, rang: r)) en double")
            }
            if let max = rangs.last {
                for r in 1...max where !vus.contains(r) {
                    resultat.append("\(formater(serie: serie, rang: r)) manquant")
                }
            }
        }
        return resultat
    }
}

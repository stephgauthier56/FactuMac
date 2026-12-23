import Foundation
import SwiftData

/// Gestion commune des lignes d'un devis ou d'une facture.
protocol AvecLignes: AnyObject {
    var lignes: [Ligne] { get set }
}

extension AvecLignes {
    var lignesOrdonnees: [Ligne] { lignes.sorted { $0.ordre < $1.ordre } }

    @discardableResult
    func ajouterLigne(_ type: TypeLigne) -> Ligne {
        let ordre = (lignes.map(\.ordre).max() ?? -1) + 1
        let ligne = Ligne(type: type, ordre: ordre)
        lignes.append(ligne)
        return ligne
    }

    func supprimer(_ ligne: Ligne, contexte: ModelContext) {
        lignes.removeAll { $0 === ligne }
        contexte.delete(ligne)
        renumeroter()
    }

    /// Déplace une ligne d'un cran vers le haut (-1) ou vers le bas (+1).
    func deplacer(_ ligne: Ligne, de decalage: Int) {
        var triees = lignesOrdonnees
        guard let i = triees.firstIndex(where: { $0 === ligne }) else { return }
        let j = i + decalage
        guard triees.indices.contains(j) else { return }
        triees.swapAt(i, j)
        for (k, l) in triees.enumerated() { l.ordre = k }
    }

    func renumeroter() {
        for (k, l) in lignesOrdonnees.enumerated() { l.ordre = k }
    }
}

extension Devis: AvecLignes {}
extension Facture: AvecLignes {}
extension FactureRecurrente: AvecLignes {}

/// Ce qu'un devis et une facture ont en commun pour désigner leur client.
protocol AvecClient: AnyObject {
    var client: Client? { get }
    var clientFige: Data? { get }
}

extension AvecClient {
    /// Nom du client figé à l'émission, sinon celui de la fiche client.
    var nomClient: String {
        Coordonnees.decode(clientFige)?.nom ?? client?.nomAffiche ?? "Sans client"
    }
}

extension Devis: AvecClient {}
extension Facture: AvecClient {}

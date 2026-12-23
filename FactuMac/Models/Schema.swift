import SwiftData

enum SchemaFactuMac {
    static let modeles: [any PersistentModel.Type] = [
        Entreprise.self, Client.self, Devis.self, Facture.self, Ligne.self, MandatDebours.self, Compteur.self,
        Paiement.self, ParametresFiscaux.self, DeclarationURSSAF.self, Article.self, Achat.self,
        FactureRecurrente.self,
    ]
}

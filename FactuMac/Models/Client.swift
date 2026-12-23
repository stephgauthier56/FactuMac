import Foundation
import SwiftData

enum TypeClient: String, Codable, CaseIterable, Identifiable {
    case professionnel
    case particulier

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .professionnel: "Professionnel"
        case .particulier: "Particulier"
        }
    }
}

@Model
final class Client {
    var typeRaw: String = "professionnel"
    var raisonSociale: String = ""
    var nomContact: String = ""
    var siret: String = ""
    var tvaIntracom: String = ""
    var codeNAF: String = ""
    /// Adresse de facturation électronique (annuaire des plateformes agréées), sans le préfixe « 0225: ».
    /// Vide : le SIREN sert d'adresse.
    var adresseFacturation: String = ""

    var adresse: String = ""
    var complementAdresse: String = ""
    var codePostal: String = ""
    var ville: String = ""
    var pays: String = "France"

    var email: String = ""
    var telephone: String = ""
    var notes: String = ""
    var dateCreation: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Devis.client)
    var devis: [Devis] = []
    @Relationship(deleteRule: .nullify, inverse: \Facture.client)
    var factures: [Facture] = []
    @Relationship(deleteRule: .cascade, inverse: \MandatDebours.client)
    var mandats: [MandatDebours] = []
    @Relationship(deleteRule: .nullify, inverse: \FactureRecurrente.client)
    var recurrences: [FactureRecurrente] = []

    init() {}

    /// Un client qui a des devis, des factures ou une facture récurrente ne peut pas être supprimé.
    var aDesDocuments: Bool { !devis.isEmpty || !factures.isEmpty || !recurrences.isEmpty }

    var type: TypeClient {
        get { TypeClient(rawValue: typeRaw) ?? .professionnel }
        set { typeRaw = newValue.rawValue }
    }

    var nomAffiche: String {
        if !raisonSociale.isEmpty { return raisonSociale }
        if !nomContact.isEmpty { return nomContact }
        return "Client sans nom"
    }

    var siren: String { String(IdentifiantsEntreprise.chiffres(siret).prefix(9)) }
}

/// Copie modifiable d'un client, pour que les formulaires ne touchent la base
/// qu'au moment de l'enregistrement.
struct ClientBrouillon: Equatable {
    var type: TypeClient = .professionnel
    var raisonSociale = ""
    var nomContact = ""
    var siret = ""
    var tvaIntracom = ""
    var codeNAF = ""
    var adresseFacturation = ""
    var adresse = ""
    var complementAdresse = ""
    var codePostal = ""
    var ville = ""
    var pays = "France"
    var email = ""
    var telephone = ""
    var notes = ""

    init() {}

    init(client: Client) {
        type = client.type
        raisonSociale = client.raisonSociale
        nomContact = client.nomContact
        siret = client.siret
        tvaIntracom = client.tvaIntracom
        codeNAF = client.codeNAF
        adresseFacturation = client.adresseFacturation
        adresse = client.adresse
        complementAdresse = client.complementAdresse
        codePostal = client.codePostal
        ville = client.ville
        pays = client.pays
        email = client.email
        telephone = client.telephone
        notes = client.notes
    }

    var estValide: Bool {
        let aUnNom = !raisonSociale.trimmingCharacters(in: .whitespaces).isEmpty
            || !nomContact.trimmingCharacters(in: .whitespaces).isEmpty
        let siretOK = type == .particulier || siret.isEmpty || IdentifiantsEntreprise.estSIRETValide(siret)
        return aUnNom && siretOK
    }

    func appliquer(a client: Client) {
        client.type = type
        client.raisonSociale = type == .professionnel ? raisonSociale.trimmingCharacters(in: .whitespaces) : ""
        client.nomContact = nomContact.trimmingCharacters(in: .whitespaces)
        client.siret = type == .professionnel ? IdentifiantsEntreprise.chiffres(siret) : ""
        client.tvaIntracom = type == .professionnel ? tvaIntracom.replacingOccurrences(of: " ", with: "").uppercased() : ""
        client.codeNAF = type == .professionnel ? codeNAF : ""
        client.adresseFacturation = type == .professionnel ? AnnuaireFacturation.normaliser(adresseFacturation) : ""
        client.adresse = adresse
        client.complementAdresse = complementAdresse
        client.codePostal = codePostal
        client.ville = ville
        client.pays = pays
        client.email = email.trimmingCharacters(in: .whitespaces)
        client.telephone = telephone
        client.notes = notes
    }

    /// Remplit l'identification et l'adresse à partir de l'annuaire des entreprises.
    mutating func remplir(avec trouvee: EntrepriseTrouvee) {
        type = .professionnel
        raisonSociale = trouvee.nom
        siret = trouvee.siret
        tvaIntracom = trouvee.tvaIntracom ?? ""
        codeNAF = trouvee.codeNAF
        adresseFacturation = ""
        adresse = trouvee.adresse
        complementAdresse = ""
        codePostal = trouvee.codePostal
        ville = trouvee.ville
        pays = "France"
    }
}

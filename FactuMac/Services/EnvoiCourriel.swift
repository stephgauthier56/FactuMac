import AppKit
import SwiftData

/// Prépare un message dans Mail avec le PDF en pièce jointe, l'adresse du client et un objet remplis.
@MainActor
enum EnvoiCourriel {
    enum Erreur: LocalizedError {
        case pdfAbsent, serviceIndisponible
        var errorDescription: String? {
            switch self {
            case .pdfAbsent: "Le PDF du document est introuvable."
            case .serviceIndisponible: "Aucune application de messagerie n'est configurée sur ce Mac."
            }
        }
    }

    static func envoyer(devis: Devis, entreprise: Entreprise) throws {
        let numero = devis.numero ?? ""
        let objet = devis.objet.isEmpty ? "" : " – \(devis.objet)"
        try envoyer(pdf: devis.pdf,
                    nomFichier: ContenuDocument(devis: devis, entreprise: entreprise).nomFichier,
                    destinataire: devis.client?.email ?? "",
                    sujet: "Devis \(numero)\(objet)",
                    corps: corps(contact: devis.client?.nomContact ?? "",
                                 phrase: "Veuillez trouver ci-joint le devis \(numero), valable jusqu'au \(devis.dateFinValidite.formatted(date: .long, time: .omitted)).",
                                 entreprise: entreprise))
    }

    static func envoyer(facture: Facture, entreprise: Entreprise) throws {
        let numero = facture.numero ?? ""
        let libelle = facture.type.libelle
        let objet = facture.objet.isEmpty ? "" : " – \(facture.objet)"
        var phrase = "Veuillez trouver ci-joint \(facture.type == .avoir ? "l'avoir" : "la \(libelle.lowercased())") \(numero)"
        if facture.type != .avoir {
            phrase += ", d'un montant de \(Montant.texte(facture.totaux.netAPayer)), payable "
            phrase += facture.delaiPaiementJours == 0
                ? "à réception."
                : "au plus tard le \(facture.dateEcheance.formatted(date: .long, time: .omitted))."
        } else {
            phrase += "."
        }
        phrase += phraseCarte(facture)
        try envoyer(pdf: facture.pdf,
                    nomFichier: ContenuDocument(facture: facture, entreprise: entreprise).nomFichier,
                    destinataire: facture.client?.email ?? "",
                    sujet: "\(libelle) \(numero)\(objet)",
                    corps: corps(contact: facture.client?.nomContact ?? "", phrase: phrase, entreprise: entreprise))
    }

    /// Relance d'une facture échue, avec la facture en pièce jointe. Le ton suit le nombre de relances déjà faites ;
    /// la relance est notée sur la facture une fois l'e-mail ouvert dans Mail.
    static func relancer(facture: Facture, entreprise: Entreprise) throws {
        let numero = facture.numero ?? ""
        let date = facture.dateEmission.formatted(date: .long, time: .omitted)
        let echeance = facture.dateEcheance.formatted(date: .long, time: .omitted)
        var phrase = "Sauf erreur de ma part, la facture \(numero) du \(date), arrivée à échéance le \(echeance), "
        phrase += facture.montantEncaisse > 0
            ? "n'a été réglée qu'en partie : il reste \(Montant.texte(facture.resteDu)) à payer."
            : "d'un montant de \(Montant.texte(facture.resteDu)), n'a pas encore été réglée."
        phrase += phraseCarte(facture)
        phrase += suiteRelance(facture, rang: facture.relances.count + 1)
        phrase += "\n\nVous la trouverez de nouveau ci-jointe. Si le paiement est en cours, merci de ne pas tenir compte de ce message."
        try envoyer(pdf: facture.pdf,
                    nomFichier: ContenuDocument(facture: facture, entreprise: entreprise).nomFichier,
                    destinataire: facture.client?.email ?? "",
                    sujet: sujetRelance(numero, rang: facture.relances.count + 1),
                    corps: corps(contact: facture.client?.nomContact ?? "", phrase: phrase, entreprise: entreprise))
        facture.relances.append(Date())
        try facture.modelContext?.save()
    }

    static func sujetRelance(_ numero: String, rang: Int) -> String {
        switch rang {
        case ...1: "Rappel : facture \(numero) en attente de paiement"
        case 2: "Deuxième rappel : facture \(numero) en attente de paiement"
        default: "Relance n° \(rang) : facture \(numero) impayée"
        }
    }

    /// Phrase ajoutée à partir de la deuxième relance.
    static func suiteRelance(_ facture: Facture, rang: Int) -> String {
        guard rang >= 2 else { return "" }
        var phrase = "\n\nMon précédent message est resté sans réponse. Merci de procéder au règlement, ou de me dire si quelque chose le retarde."
        if rang >= 3 {
            phrase += "\n\nJe vous rappelle que les pénalités de retard prévues sur la facture sont dues depuis l'échéance"
            phrase += facture.client?.type == .professionnel
                ? ", ainsi que l'indemnité forfaitaire de 40 € pour frais de recouvrement."
                : "."
        }
        return phrase
    }

    /// Lien de paiement par carte, s'il est encore actif.
    static func phraseCarte(_ facture: Facture) -> String {
        guard facture.type != .avoir, facture.lienPaiementActif, !facture.lienPaiementURL.isEmpty else { return "" }
        return "\n\nVous pouvez régler par carte bancaire en ligne, en toute sécurité : \(facture.lienPaiementURL)"
    }

    private static func corps(contact: String, phrase: String, entreprise: Entreprise) -> String {
        let salutation = contact.isEmpty ? "Bonjour," : "Bonjour \(contact),"
        let nom = entreprise.nomCommercial.isEmpty ? entreprise.nom : entreprise.nomCommercial
        let signature = [nom, entreprise.telephone].filter { !$0.isEmpty }.joined(separator: "\n")
        return "\(salutation)\n\n\(phrase)\n\nJe reste à votre disposition pour toute question.\n\nCordialement,\n\(signature)\n"
    }

    private static func envoyer(pdf: Data?, nomFichier: String, destinataire: String, sujet: String, corps: String) throws {
        guard let pdf else { throw Erreur.pdfAbsent }
        guard let service = NSSharingService(named: .composeEmail) else { throw Erreur.serviceIndisponible }
        let dossier = FileManager.default.temporaryDirectory.appending(path: "Envois", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let nom = nomFichier.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let fichier = dossier.appending(path: nom + ".pdf")
        try pdf.write(to: fichier, options: .atomic)
        if !destinataire.isEmpty { service.recipients = [destinataire] }
        service.subject = sujet
        guard service.canPerform(withItems: [corps, fichier]) else { throw Erreur.serviceIndisponible }
        service.perform(withItems: [corps, fichier])
    }
}

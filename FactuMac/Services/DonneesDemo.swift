import Foundation
import SwiftData

/// Données fictives d'une base de démonstration : entreprise, clients, catalogue,
/// devis accepté, acompte et solde émis, encaissements. Les SIRET sont inventés (clé valide, SIREN en 999) :
/// ne jamais y mettre celui d'une vraie entreprise.
@MainActor
enum DonneesDemo {
    static func remplir(_ contexte: ModelContext) {
        let e = Entreprise.courante(contexte)
        e.nom = "Camille Exemple"
        e.siret = "99910204900015"
        e.adresse = "1 rue de la Paix"
        e.codePostal = "56000"
        e.ville = "Vannes"
        e.email = "contact@exemple.fr"
        e.iban = "FR76 3000 6000 0112 3456 7890 189"
        e.bic = "AGRIFRPP"

        let boulangerie = Client()
        boulangerie.raisonSociale = "Boulangerie Exemple"
        boulangerie.nomContact = "Julie Exemple"
        boulangerie.siret = "99920317700004"
        boulangerie.adresse = "2 place du Marché"
        boulangerie.codePostal = "56000"
        boulangerie.ville = "Vannes"
        contexte.insert(boulangerie)

        let particulier = Client()
        particulier.type = .particulier
        particulier.nomContact = "Dominique Essai"
        particulier.adresse = "8 rue des Lilas"
        particulier.codePostal = "29000"
        particulier.ville = "Quimper"
        contexte.insert(particulier)

        let catalogue: [(String, String, TypeLigne, String, Decimal)] = [
            ("SITE-VIT", "Création d'un site vitrine", .prestation, "forfait", 1200),
            ("RS-MOIS", "Gestion des réseaux sociaux", .prestation, "mois", 350),
            ("FORM-H", "Formation WordPress", .prestation, "heure", 60),
            ("NDD", "Nom de domaine (1 an)", .frais, "an", 12),
            ("HEB-AN", "Hébergement annuel (au nom du client)", .debours, "", Decimal(string: "89.90")!),
        ]
        var articles: [String: Article] = [:]
        for (r, d, t, u, p) in catalogue {
            let a = Article(reference: r, designation: d, type: t, unite: u, prixUnitaire: p)
            contexte.insert(a)
            articles[r] = a
        }

        let mandat = MandatDebours(client: boulangerie, nature: "Hébergement et nom de domaine", plafond: 300)
        contexte.insert(mandat)

        // Registre des achats : un hébergement refacturé en débours, une licence encore à refacturer,
        // un abonnement pour l'activité.
        func achat(_ jours: Int, _ fournisseur: String, _ designation: String, _ montant: Decimal, _ d: DestinationAchat,
                   _ c: CategorieAchat, _ numero: String) -> Achat {
            let a = Achat(date: Calendar.current.date(byAdding: .day, value: -jours, to: Date())!, fournisseur: fournisseur,
                          designation: designation, montant: montant, destination: d, categorie: c,
                          client: d == .interne ? nil : boulangerie)
            a.numeroFacture = numero
            a.auNomDuClient = d == .debours
            contexte.insert(a)
            return a
        }
        let achatHebergement = achat(42, "Hébergeur Exemple", "Hébergement annuel (au nom du client)", Decimal(string: "89.90")!,
                                     .debours, .hebergement, "HB-2026-001")
        _ = achat(3, "Éditeur Exemple", "Licence extension formulaires (1 an)", 59, .frais, .licence, "ED-4471")
        _ = achat(10, "Logiciel Exemple", "Abonnement retouche photo", Decimal(string: "23.99")!, .interne, .logiciel, "LX-889")

        // Devis accepté avec acompte de 30 %, puis acompte et solde émis et encaissés en partie.
        let cal = Calendar.current
        let maintenant = Date()
        func ilYa(_ jours: Int) -> Date { cal.date(byAdding: .day, value: -jours, to: maintenant)! }

        let devis = Devis(client: boulangerie)
        contexte.insert(devis)
        devis.objet = "Création du site vitrine"
        devis.delaiExecution = "4 semaines après acceptation"
        devis.pourcentageAcompte = 30
        for r in ["SITE-VIT", "FORM-H", "NDD"] { devis.ajouterLigne(.prestation).appliquer(articles[r]!) }
        devis.lignesOrdonnees[1].quantite = 2
        let heb = devis.ajouterLigne(.debours)
        heb.appliquer(articles["HEB-AN"]!)
        heb.fournisseur = "Hébergeur Exemple"
        heb.referenceFournisseur = "HB-2026-001"
        heb.justificatifAuNomDuClient = true
        heb.mandat = mandat
        heb.reprendre(achatHebergement)
        do {
            try Emission.finaliser(devis, entreprise: e, contexte: contexte, le: ilYa(40))
            devis.statut = .accepte
            devis.dateAcceptation = ilYa(35)
            let acompte = Conversion.acompte(depuis: devis, entreprise: e, contexte: contexte)
            try Emission.emettre(acompte, entreprise: e, contexte: contexte, le: ilYa(35))
            try Encaissement.enregistrer(acompte.resteDu, sur: acompte, le: ilYa(33), mode: .virement, reference: "VIR BOULANGERIE", contexte: contexte)
            let solde = Conversion.solde(depuis: devis, entreprise: e, contexte: contexte)
            try Emission.emettre(solde, entreprise: e, contexte: contexte, le: ilYa(5))

            // Facture mensuelle à un particulier, réglée par Wero.
            let f = Facture(client: particulier)
            contexte.insert(f)
            f.objet = "Animation des réseaux sociaux"
            f.ajouterLigne(.prestation).appliquer(articles["RS-MOIS"]!)
            f.debutPrestation = ilYa(30)
            f.finPrestation = ilYa(1)
            try Emission.emettre(f, entreprise: e, contexte: contexte, le: ilYa(1))
            try Encaissement.enregistrer(200, sur: f, le: maintenant, mode: .wero, contexte: contexte)
        } catch {
            assertionFailure("Données de démonstration : \(error)")
        }

        // Forfait mensuel préparé automatiquement au début de chaque mois.
        let forfait = Recurrences.nouvelle(contexte: contexte)
        forfait.client = boulangerie
        forfait.objet = "Gestion des réseaux sociaux"
        forfait.lignesOrdonnees[0].appliquer(articles["RS-MOIS"]!)
        forfait.active = true

        // Un devis encore en brouillon.
        let brouillon = Devis(client: particulier)
        contexte.insert(brouillon)
        brouillon.objet = "Formation aux réseaux sociaux"
        brouillon.ajouterLigne(.prestation).appliquer(articles["FORM-H"]!)
        brouillon.lignesOrdonnees[0].quantite = 6
        try? contexte.save()
    }
}

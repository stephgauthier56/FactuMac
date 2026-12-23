import Foundation

/// Tout ce qui s'imprime sur un devis ou une facture, calculé à partir des modèles.
/// Les mentions légales sont générées ici, jamais saisies à la main.
struct ContenuDocument {
    struct Info: Hashable { var libelle: String; var valeur: String }
    struct LigneImprimee: Hashable {
        var designation: String
        var detail: String = ""
        var quantite: String = ""
        var prixUnitaire: String = ""
        var montant: String
    }
    struct Total: Hashable { var libelle: String; var montant: String; var emphase = false }

    var titre: String
    var numero: String
    var estBrouillon: Bool
    var emetteur: Coordonnees
    var client: Coordonnees
    var infos: [Info]
    var objet: String
    var prestations: [LigneImprimee]
    var debours: [LigneImprimee]
    var totaux: [Total]
    var mentions: [String]
    var iban: String
    var bic: String
    var zoneAcceptation: Bool
    var notes: String
    /// Couleur des titres et des filets (« #RRGGBB »), vide pour le rendu noir et gris.
    var couleur: String = ""
    /// Logo de l'entreprise (PNG préparé par `LogoEntreprise`), affiché en haut à gauche.
    var logo: Data?
    /// Lien de paiement par carte (Stripe), imprimé avec son QR code ; vide s'il n'y en a pas.
    var lienPaiement: String = ""
    var lienPaiementTest = false

    static let mentionDebours = "Débours (art. 267 II 2° du CGI) : sommes avancées au nom et pour le compte du client, refacturées au centime près et exclues du chiffre d'affaires."

    static func date(_ d: Date) -> String {
        d.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "fr_FR")))
    }

    /// « 3 janvier 2027 », en français quelle que soit la langue du Mac (e-mails aux clients).
    static func dateLongue(_ d: Date) -> String {
        d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
    }

    private static func quantite(_ q: Decimal) -> String {
        q.formatted(.number.locale(Locale(identifier: "fr_FR")))
    }

    /// Unité accordée en nombre : « 3 heures », « 1,5 heure », « 2 mois ». Seul un mot simple est mis au
    /// pluriel ; abréviations (« h », « m² », « u. ») et expressions (« jour homme ») restent telles quelles.
    static func unite(_ unite: String, quantite q: Decimal) -> String {
        let u = unite.trimmingCharacters(in: .whitespaces)
        guard abs(q) >= 2, u.count >= 3, u.allSatisfy({ $0.isLetter || $0 == "-" }), u.last?.isLetter == true,
              u.lowercased() == u, let fin = u.last, !"sxz".contains(fin) else { return u }
        return u.hasSuffix("eau") || u.hasSuffix("eu") ? u + "x" : u + "s"
    }

    private static func imprimer(_ lignes: [Ligne]) -> (prestations: [LigneImprimee], debours: [LigneImprimee]) {
        var p: [LigneImprimee] = []
        var d: [LigneImprimee] = []
        for l in lignes {
            if l.type == .debours {
                let detail = [l.fournisseur, l.referenceFournisseur.isEmpty ? "" : "facture \(l.referenceFournisseur)"]
                    .filter { !$0.isEmpty }.joined(separator: ", ")
                d.append(LigneImprimee(designation: l.designation, detail: detail, montant: Montant.texte(l.montant)))
            } else {
                var detail = l.referenceArticle.isEmpty ? "" : "Réf. \(l.referenceArticle)"
                if l.type == .frais { detail += (detail.isEmpty ? "" : " · ") + "Frais refacturés" }
                if l.remise != 0 { detail += (detail.isEmpty ? "" : " · ") + "Remise \(Montant.texte(l.remise))" }
                let unite = Self.unite(l.unite, quantite: l.quantite)
                let q = quantite(l.quantite) + (unite.isEmpty ? "" : " \(unite)")
                p.append(LigneImprimee(designation: l.designation, detail: detail, quantite: q,
                                       prixUnitaire: Montant.texte(l.prixUnitaire), montant: Montant.texte(l.montant)))
            }
        }
        return (p, d)
    }

    // MARK: - Devis

    init(devis: Devis, entreprise: Entreprise) {
        let emetteur = Coordonnees.decode(devis.emetteurFige) ?? Coordonnees(entreprise: entreprise)
        let client = Coordonnees.decode(devis.clientFige)
            ?? devis.client.map { Coordonnees(client: $0) }
            ?? Coordonnees(nom: "Client à choisir", adresse: [])
        let lignes = Self.imprimer(devis.lignesOrdonnees)
        let t = devis.totaux
        let nature = devis.nature(defaut: devis.categorieParDefaut(entreprise))

        var infos = [Info(libelle: "Date", valeur: Self.date(devis.dateEmission)),
                     Info(libelle: "Valable jusqu'au", valeur: Self.date(devis.dateFinValidite))]
        if !devis.delaiExecution.isEmpty { infos.append(Info(libelle: "Exécution", valeur: devis.delaiExecution)) }

        var totaux = [Total(libelle: nature == .services ? "Total prestations HT" : "Total HT", montant: Montant.texte(t.prestations))]
        totaux.append(Total(libelle: "TVA", montant: "non applicable"))
        if t.debours != 0 { totaux.append(Total(libelle: "Débours (estimation)", montant: Montant.texte(t.debours))) }
        totaux.append(Total(libelle: "Total", montant: Montant.texte(t.total), emphase: true))

        // Un brouillon prendra la date du jour quand il sera finalisé.
        let dateMention = devis.statut == .brouillon ? Date() : devis.dateEmission
        var mentions = [entreprise.mentionTVA(le: dateMention), nature.mention, "Devis gratuit."]
        if devis.pourcentageAcompte > 0 {
            mentions.append("Acompte de \(Self.quantite(devis.pourcentageAcompte)) % à la signature, soit \(Montant.texte(devis.montantAcompteDemande)), facturé à l'acceptation du devis. Solde \(nature == .biens ? "à la livraison" : "à la fin de la prestation").")
        }
        mentions.append("Paiement à \(entreprise.delaiPaiementJours == 0 ? "réception" : "\(entreprise.delaiPaiementJours) jours") de la date de facture.")
        if !lignes.debours.isEmpty { mentions.append(Self.mentionDebours) }

        self.init(titre: "Devis", numero: devis.numero ?? "BROUILLON", estBrouillon: devis.numero == nil,
                  emetteur: emetteur, client: client, infos: infos, objet: devis.objet,
                  prestations: lignes.prestations, debours: lignes.debours, totaux: totaux, mentions: mentions,
                  iban: "", bic: "", zoneAcceptation: true, notes: devis.notes)
        couleur = entreprise.couleurDocuments
        logo = entreprise.logo
    }

    // MARK: - Facture

    init(facture: Facture, entreprise: Entreprise) {
        let emetteur = Coordonnees.decode(facture.emetteurFige) ?? Coordonnees(entreprise: entreprise)
        let client = Coordonnees.decode(facture.clientFige)
            ?? facture.client.map { Coordonnees(client: $0) }
            ?? Coordonnees(nom: "Client à choisir", adresse: [])
        let lignes = Self.imprimer(facture.lignesOrdonnees)
        let t = facture.totaux
        let nature = facture.nature(defaut: facture.categorieParDefaut(entreprise))

        var infos = [Info(libelle: "Date d'émission", valeur: Self.date(facture.dateEmission))]
        if facture.type == .acompte {
            infos.append(Info(libelle: "Versement attendu le", valeur: Self.date(facture.dateEcheance)))
        } else if let fin = facture.finPrestation, !Calendar.current.isDate(fin, inSameDayAs: facture.debutPrestation) {
            infos.append(Info(libelle: nature == .biens ? "Livraison" : "Prestation", valeur: "du \(Self.date(facture.debutPrestation)) au \(Self.date(fin))"))
        } else {
            infos.append(Info(libelle: nature == .biens ? "Date de livraison" : "Date de la prestation", valeur: Self.date(facture.debutPrestation)))
        }
        if facture.type != .avoir {
            infos.append(Info(libelle: "Échéance", valeur: Self.date(facture.dateEcheance)))
        }
        if let devis = facture.devis, let n = devis.numero {
            infos.append(Info(libelle: "Devis", valeur: "\(n) du \(Self.date(devis.dateEmission))"))
        }
        if !facture.referenceOrigine.isEmpty {
            infos.append(Info(libelle: "Facture corrigée", valeur: facture.referenceOrigine))
        }
        if !facture.numeroBonCommande.isEmpty {
            infos.append(Info(libelle: "Bon de commande", valeur: facture.numeroBonCommande))
        }
        if !facture.adresseExecution.isEmpty {
            infos.append(Info(libelle: "Lieu d'exécution", valeur: facture.adresseExecution))
        }

        var totaux = [Total(libelle: nature == .services ? "Total prestations HT" : "Total HT", montant: Montant.texte(t.prestations)),
                      Total(libelle: "TVA", montant: "non applicable")]
        if t.debours != 0 { totaux.append(Total(libelle: "Total débours", montant: Montant.texte(t.debours))) }
        for a in facture.acomptesDeduits {
            totaux.append(Total(libelle: "Acompte \(a.numero) du \(Self.date(a.date))", montant: "− " + Montant.texte(a.montant)))
        }
        switch facture.type {
        case .avoir:
            totaux.append(Total(libelle: "Montant de l'avoir", montant: Montant.texte(t.netAPayer), emphase: true))
        case .solde:
            totaux.append(Total(libelle: "Reste à payer", montant: Montant.texte(t.netAPayer), emphase: true))
        default:
            totaux.append(Total(libelle: "Net à payer", montant: Montant.texte(t.netAPayer), emphase: true))
        }

        // Un brouillon prendra la date du jour quand il sera émis.
        let dateMention = facture.estEmise ? facture.dateEmission : Date()
        var mentions = [entreprise.mentionTVA(le: dateMention), nature.mention]
        if facture.type == .avoir {
            mentions.append("Cet avoir annule ou réduit la facture \(facture.referenceOrigine). Il sera remboursé ou déduit d'un prochain règlement.")
        } else {
            mentions.append(entreprise.mentionPenalites)
            if client.estProfessionnel {
                mentions.append("Indemnité forfaitaire pour frais de recouvrement : 40 €.")
            }
            mentions.append("Escompte pour paiement anticipé : néant.")
            mentions.append("Règlement par virement, carte bancaire ou Wero.")
        }
        if facture.type == .acompte {
            mentions.append("Acompte : il engage définitivement les deux parties et sera déduit de la facture de solde.")
        }
        if !lignes.debours.isEmpty { mentions.append(Self.mentionDebours) }

        let banque = facture.type != .avoir
        self.init(titre: facture.type.libelle, numero: facture.numero ?? "BROUILLON", estBrouillon: !facture.estEmise,
                  emetteur: emetteur, client: client, infos: infos, objet: facture.objet,
                  prestations: lignes.prestations, debours: lignes.debours, totaux: totaux, mentions: mentions,
                  iban: banque ? entreprise.iban : "", bic: banque ? entreprise.bic : "",
                  zoneAcceptation: false, notes: facture.notes)
        couleur = entreprise.couleurDocuments
        logo = entreprise.logo
        if banque && facture.lienPaiementActif && !facture.lienPaiementURL.isEmpty {
            lienPaiement = facture.lienPaiementURL
            lienPaiementTest = facture.lienPaiementTest
        }
    }

    private init(titre: String, numero: String, estBrouillon: Bool, emetteur: Coordonnees, client: Coordonnees,
                 infos: [Info], objet: String, prestations: [LigneImprimee], debours: [LigneImprimee],
                 totaux: [Total], mentions: [String], iban: String, bic: String, zoneAcceptation: Bool, notes: String) {
        self.titre = titre
        self.numero = numero
        self.estBrouillon = estBrouillon
        self.emetteur = emetteur
        self.client = client
        self.infos = infos
        self.objet = objet
        self.prestations = prestations
        self.debours = debours
        self.totaux = totaux
        self.mentions = mentions.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        self.iban = iban
        self.bic = bic
        self.zoneAcceptation = zoneAcceptation
        self.notes = notes
    }

    var nomFichier: String {
        let base = estBrouillon ? "\(titre) brouillon" : "\(titre) \(numero)"
        return base + " – " + client.nom
    }
}

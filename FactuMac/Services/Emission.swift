import Foundation
import SwiftData

enum ErreurEmission: LocalizedError {
    case incomplet([String])
    case dejaEmis

    var errorDescription: String? {
        switch self {
        case .incomplet(let problemes): "Document incomplet :\n• " + problemes.joined(separator: "\n• ")
        case .dejaEmis: "Ce document est déjà émis."
        }
    }
}

/// Ajoute les données Factur-X au PDF d'une facture émise avant leur prise en charge.
/// Le rendu visuel archivé n'est pas modifié.
@MainActor
enum ConversionFacturX {
    static func convertir(_ facture: Facture, entreprise: Entreprise, contexte: ModelContext) throws {
        guard facture.estEmise, let pdf = facture.pdf, !FacturX.estFacturX(pdf) else { return }
        facture.pdf = try FacturX.pdf(pdf, facture: facture, entreprise: entreprise)
        try contexte.save()
    }
}

/// Contrôles avant émission : on refuse d'émettre un document auquel il manque une mention obligatoire.
enum Validation {
    static func problemes(entreprise e: Entreprise) -> [String] {
        var p: [String] = []
        if e.nom.trimmingCharacters(in: .whitespaces).isEmpty { p.append("Votre nom n'est pas renseigné (Mon entreprise).") }
        if !IdentifiantsEntreprise.estSIRETValide(e.siret) { p.append("Votre SIRET est absent ou invalide (Mon entreprise).") }
        if e.adresse.isEmpty || e.codePostal.isEmpty || e.ville.isEmpty { p.append("Votre adresse est incomplète (Mon entreprise).") }
        return p
    }

    static func problemes(client: Client?) -> [String] {
        guard let c = client else { return ["Aucun client n'est choisi."] }
        var p: [String] = []
        if c.adresse.isEmpty || c.ville.isEmpty { p.append("L'adresse du client est incomplète.") }
        if c.type == .professionnel && !IdentifiantsEntreprise.estSIRETValide(c.siret) {
            p.append("Le SIRET du client professionnel est absent ou invalide.")
        }
        return p
    }

    static func problemes(lignes: [Ligne]) -> [String] {
        var p: [String] = []
        if lignes.isEmpty { p.append("Le document n'a aucune ligne.") }
        for (i, l) in lignes.sorted(by: { $0.ordre < $1.ordre }).enumerated() {
            let n = i + 1
            if l.designation.trimmingCharacters(in: .whitespaces).isEmpty { p.append("Ligne \(n) : la désignation est vide.") }
            if l.montant <= 0 { p.append("Ligne \(n) : le montant doit être positif.") }
            if l.quantite <= 0 { p.append("Ligne \(n) : la quantité doit être positive.") }
        }
        return p
    }

    /// Règles propres aux débours : mandat du client, justificatif à son nom, plafond respecté.
    static func problemesDebours(lignes: [Ligne], client: Client?) -> [String] {
        var p: [String] = []
        let debours = lignes.filter { $0.type == .debours }
        for l in debours {
            let nom = l.designation.isEmpty ? "Débours" : "Débours « \(l.designation) »"
            guard let mandat = l.mandat else {
                p.append("\(nom) : aucun mandat du client n'est rattaché.")
                continue
            }
            if let client, mandat.client !== client { p.append("\(nom) : le mandat appartient à un autre client.") }
            if !l.justificatifAuNomDuClient { p.append("\(nom) : la facture du fournisseur doit être au nom du client.") }
            if l.fournisseur.isEmpty || l.referenceFournisseur.isEmpty {
                p.append("\(nom) : indiquez le fournisseur et le numéro de sa facture.")
            }
        }
        let parMandat = Dictionary(grouping: debours.filter { $0.mandat != nil }, by: { ObjectIdentifier($0.mandat!) })
        for lignesMandat in parMandat.values {
            let mandat = lignesMandat[0].mandat!
            let total = mandat.montantConsomme + lignesMandat.reduce(0) { $0 + $1.montant }
            if total > mandat.plafond {
                p.append("Le mandat « \(mandat.nature) » serait dépassé : \(Montant.texte(total)) pour un plafond de \(Montant.texte(mandat.plafond)).")
            }
        }
        return p
    }

    static func problemes(facture f: Facture, entreprise: Entreprise) -> [String] {
        var p = problemes(entreprise: entreprise) + problemes(client: f.client) + problemes(lignes: f.lignes)
        if f.type != .avoir { p += problemesDebours(lignes: f.lignes, client: f.client) }
        if let fin = f.finPrestation, fin < f.debutPrestation { p.append("La fin de la prestation précède son début.") }
        switch f.type {
        case .acompte:
            if f.devis == nil { p.append("Une facture d'acompte doit être rattachée à un devis.") }
            else if f.devis?.statut != .accepte { p.append("Le devis doit être accepté avant de facturer un acompte.") }
        case .solde:
            if f.devis == nil { p.append("Une facture de solde doit être rattachée à un devis.") }
            if f.totaux.netAPayer < 0 { p.append("Les acomptes dépassent le total : le reste à payer est négatif.") }
        case .avoir:
            if f.referenceOrigine.isEmpty { p.append("Un avoir doit indiquer la facture qu'il corrige.") }
            if let origine = f.factureOrigine, f.totaux.netAPayer > origine.netApresAvoirs {
                p.append("L'avoir dépasse ce qui reste facturé sur \(origine.numero ?? "la facture") (\(Montant.texte(origine.netApresAvoirs))).")
            }
        case .standard:
            break
        }
        return p
    }

    static func problemes(devis d: Devis, entreprise: Entreprise) -> [String] {
        var p = problemes(entreprise: entreprise) + problemes(lignes: d.lignes)
        if d.client == nil { p.append("Aucun client n'est choisi.") }
        if d.pourcentageAcompte < 0 || d.pourcentageAcompte > 100 { p.append("Le pourcentage d'acompte doit être compris entre 0 et 100.") }
        return p
    }
}

/// Émission : numéro attribué, identités figées, PDF archivé, document verrouillé.
/// Tout est enregistré d'un bloc ; en cas d'échec rien n'est conservé, pas même le numéro.
@MainActor
enum Emission {
    /// `lien` : lien de paiement par carte créé juste avant, imprimé sur la facture (voir `PaiementEnLigne`).
    static func emettre(_ facture: Facture, entreprise: Entreprise, contexte: ModelContext, le date: Date = Date(),
                        lien: LienStripe? = nil) throws {
        guard !facture.estEmise else { throw ErreurEmission.dejaEmis }
        let p = Validation.problemes(facture: facture, entreprise: entreprise)
        guard p.isEmpty else { throw ErreurEmission.incomplet(p) }
        do {
            facture.dateEmission = date
            facture.figerCategories(entreprise.activite)
            facture.numero = try Numerotation.attribuer(Numerotation.prefixeFacture, date: date, contexte: contexte)
            facture.emetteurFige = Coordonnees(entreprise: entreprise).encode()
            facture.clientFige = facture.client.map { Coordonnees(client: $0) }?.encode()
            if facture.type == .solde {
                facture.acomptesFiges = try JSONEncoder().encode(facture.acomptesDeduits)
            }
            facture.estEmise = true
            if let lien {
                facture.lienPaiementURL = lien.url
                facture.lienPaiementID = lien.id
                facture.lienPaiementActif = true
                facture.lienPaiementTest = lien.estTest
                facture.lienPaiementMontant = facture.totaux.netAPayer
            }
            let visuel = RenduPDF.pdf(ContenuDocument(facture: facture, entreprise: entreprise))
            // Facture électronique Factur-X ; en cas d'échec imprévu, le PDF simple est gardé
            // et pourra être converti plus tard depuis la fiche de la facture.
            facture.pdf = (try? FacturX.pdf(visuel, facture: facture, entreprise: entreprise, le: date)) ?? visuel
            try contexte.save()
        } catch {
            contexte.rollback()
            throw error
        }
    }

    static func finaliser(_ devis: Devis, entreprise: Entreprise, contexte: ModelContext, le date: Date = Date()) throws {
        guard devis.statut == .brouillon else { throw ErreurEmission.dejaEmis }
        let p = Validation.problemes(devis: devis, entreprise: entreprise)
        guard p.isEmpty else { throw ErreurEmission.incomplet(p) }
        do {
            devis.dateEmission = date
            devis.figerCategories(entreprise.activite)
            if devis.numero == nil {
                devis.numero = try Numerotation.attribuer(Numerotation.prefixeDevis, date: date, contexte: contexte)
            }
            devis.emetteurFige = Coordonnees(entreprise: entreprise).encode()
            devis.clientFige = devis.client.map { Coordonnees(client: $0) }?.encode()
            devis.statut = .envoye
            devis.pdf = RenduPDF.pdf(ContenuDocument(devis: devis, entreprise: entreprise))
            try contexte.save()
        } catch {
            contexte.rollback()
            throw error
        }
    }
}

/// Création de documents à partir d'autres : devis → facture, acompte, solde ; facture → avoir.
enum Conversion {
    private static func copier(_ lignes: [Ligne], vers facture: Facture) {
        for l in lignes { facture.lignes.append(l.copie()) }
    }

    private static func nouvelleFacture(_ type: TypeFacture, devis: Devis, entreprise: Entreprise, contexte: ModelContext) -> Facture {
        let f = Facture(type: type, client: devis.client)
        contexte.insert(f)
        f.devis = devis
        f.objet = devis.objet
        f.delaiPaiementJours = entreprise.delaiPaiementJours
        return f
    }

    /// Facture complète du devis (sans acompte).
    static func facture(depuis devis: Devis, entreprise: Entreprise, contexte: ModelContext) -> Facture {
        let f = nouvelleFacture(.standard, devis: devis, entreprise: entreprise, contexte: contexte)
        copier(devis.lignesOrdonnees, vers: f)
        return f
    }

    /// Facture d'acompte : une ligne au pourcentage prévu par le devis (débours exclus).
    static func acompte(depuis devis: Devis, entreprise: Entreprise, contexte: ModelContext) -> Facture {
        let f = nouvelleFacture(.acompte, devis: devis, entreprise: entreprise, contexte: contexte)
        f.delaiPaiementJours = 0
        let pourcentage = devis.pourcentageAcompte > 0 ? devis.pourcentageAcompte : Decimal(entreprise.pourcentageAcompteDefaut)
        let montant = Montant.arrondi(devis.totaux.prestations * pourcentage / 100)
        let texte = pourcentage.formatted(.number.locale(Locale(identifier: "fr_FR")))
        let designation = "Acompte de \(texte) % sur le devis \(devis.numero ?? "")" + (devis.objet.isEmpty ? "" : " – \(devis.objet)")
        // Activité mixte : une ligne par catégorie, pour que l'acompte encaissé soit déclaré au bon taux.
        let ventilation = devis.ventilationLignes(defaut: devis.categorieParDefaut(entreprise)).repartir(montant)
        let categories = ventilation.categories
        for (i, c) in categories.enumerated() {
            let l = Ligne(designation: categories.count > 1 ? "\(designation) (\(c == .vente ? "ventes" : c == .serviceBIC ? "prestations BIC" : "prestations libérales"))" : designation,
                          quantite: 1, prixUnitaire: ventilation[c], ordre: i)
            l.categorie = c
            f.lignes.append(l)
        }
        if categories.isEmpty { f.lignes.append(Ligne(designation: designation, quantite: 1, prixUnitaire: montant)) }
        return f
    }

    /// Facture de solde : prix total du devis, acomptes émis déduits.
    static func solde(depuis devis: Devis, entreprise: Entreprise, contexte: ModelContext) -> Facture {
        let f = nouvelleFacture(.solde, devis: devis, entreprise: entreprise, contexte: contexte)
        copier(devis.lignesOrdonnees, vers: f)
        return f
    }

    /// Avoir total d'une facture émise ; on peut ensuite réduire les lignes pour un avoir partiel.
    static func avoir(depuis facture: Facture, contexte: ModelContext) -> Facture {
        let a = Facture(type: .avoir, client: facture.client)
        contexte.insert(a)
        a.devis = nil
        a.objet = facture.objet
        a.delaiPaiementJours = 0
        a.debutPrestation = facture.debutPrestation
        a.finPrestation = facture.finPrestation
        a.factureOrigine = facture
        a.referenceOrigine = "\(facture.numero ?? "") du \(ContenuDocument.date(facture.dateEmission))"
        if facture.type == .solde {
            // Un avoir sur solde porte sur le reste facturé, pas sur les acomptes déjà facturés.
            let ventilation = facture.ventilation
            for (i, c) in ventilation.categories.enumerated() {
                let l = Ligne(designation: "Annulation de la facture de solde \(facture.numero ?? "") (\(c == .vente ? "ventes" : "prestations"), acomptes déduits)",
                              quantite: 1, prixUnitaire: ventilation[c], ordre: i)
                l.categorie = c
                a.lignes.append(l)
            }
            copier(facture.lignesOrdonnees.filter { $0.type == .debours }, vers: a)
            for l in a.lignes where l.type == .debours { l.ordre += ventilation.categories.count }
        } else {
            copier(facture.lignesOrdonnees, vers: a)
        }
        // Un avoir garde la catégorie de la facture corrigée, même si l'activité a changé depuis.
        a.figerCategories(.liberal)
        return a
    }

    static func dupliquer(_ devis: Devis, entreprise: Entreprise, contexte: ModelContext) -> Devis {
        let d = Devis(client: devis.client)
        contexte.insert(d)
        d.objet = devis.objet
        d.delaiExecution = devis.delaiExecution
        d.pourcentageAcompte = devis.pourcentageAcompte
        d.validiteJours = entreprise.validiteDevisJours
        d.notes = devis.notes
        for l in devis.lignesOrdonnees { d.lignes.append(l.copie()) }
        return d
    }

    static func dupliquer(_ facture: Facture, contexte: ModelContext) -> Facture {
        let f = Facture(type: .standard, client: facture.client)
        contexte.insert(f)
        f.objet = facture.objet
        f.delaiPaiementJours = facture.delaiPaiementJours
        f.numeroBonCommande = ""
        f.adresseExecution = facture.adresseExecution
        f.notes = facture.notes
        for l in facture.lignesOrdonnees where l.quantite > 0 { f.lignes.append(l.copie()) }
        return f
    }
}

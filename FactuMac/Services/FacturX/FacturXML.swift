import Foundation

/// Données structurées d'une facture au format CII (UN/CEFACT Cross Industry Invoice),
/// profil Factur-X EN 16931, pour une micro-entreprise en franchise en base de TVA.
///
/// Choix propres à la franchise en base :
/// - toutes les lignes (débours compris) sont en catégorie de TVA « E » (exonérée) au taux 0,
///   avec le motif « VATEX-FR-FRANCHISE » et la mention de l'art. 293 B ;
/// - sans numéro de TVA, le SIREN est repris comme identifiant fiscal du vendeur (BT-32, schéma FC),
///   comme le prévoit la norme AFNOR XP Z12-012 (règle BR-E-02).
enum FacturXML {
    static let nomFichier = "factur-x.xml"
    static let profil = "urn:cen.eu:en16931:2017"
    static let niveauConformite = "EN 16931"

    /// Code UNTDID 1001 du type de document.
    static func codeType(_ type: TypeFacture) -> String {
        switch type {
        case .standard, .solde: "380"
        case .acompte: "386"
        case .avoir: "381"
        }
    }

    static func xml(facture f: Facture, entreprise e: Entreprise) -> Data {
        let vendeur = Coordonnees.decode(f.emetteurFige) ?? Coordonnees(entreprise: e)
        let acheteur = Coordonnees.decode(f.clientFige)
            ?? f.client.map { Coordonnees(client: $0) }
            ?? Coordonnees(nom: "Client", adresse: [])
        let t = f.totaux
        let lignes = f.lignesOrdonnees
        let estAvoir = f.type == .avoir
        let mentionTVA = e.mentionTVA.trimmingCharacters(in: .whitespaces).isEmpty
            ? "TVA non applicable, art. 293 B du CGI" : e.mentionTVA

        var x = XML()
        x.ouvrir("rsm:CrossIndustryInvoice", attributs: [
            ("xmlns:rsm", "urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100"),
            ("xmlns:qdt", "urn:un:unece:uncefact:data:standard:QualifiedDataType:100"),
            ("xmlns:ram", "urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100"),
            ("xmlns:udt", "urn:un:unece:uncefact:data:standard:UnqualifiedDataType:100"),
        ])

        // Contexte : cadre de facturation (S1 services, B1 biens, M1 mixte) et profil EN 16931.
        x.ouvrir("rsm:ExchangedDocumentContext")
        x.ouvrir("ram:BusinessProcessSpecifiedDocumentContextParameter"); x.element("ram:ID", f.nature(defaut: f.categorieParDefaut(e)).cadreFacturation); x.fermer()
        x.ouvrir("ram:GuidelineSpecifiedDocumentContextParameter"); x.element("ram:ID", profil); x.fermer()
        x.fermer()

        // En-tête : numéro, type, date et mentions.
        x.ouvrir("rsm:ExchangedDocument")
        x.element("ram:ID", f.numero ?? "")
        x.element("ram:TypeCode", codeType(f.type))
        x.date("ram:IssueDateTime", f.dateEmission)
        for (texte, code) in notes(facture: f, entreprise: e, mentionTVA: mentionTVA, acheteur: acheteur) {
            x.ouvrir("ram:IncludedNote")
            x.element("ram:Content", texte)
            x.element("ram:SubjectCode", code)
            x.fermer()
        }
        x.fermer()

        x.ouvrir("rsm:SupplyChainTradeTransaction")

        // Lignes
        for (i, l) in lignes.enumerated() {
            x.ouvrir("ram:IncludedSupplyChainTradeLineItem")
            x.ouvrir("ram:AssociatedDocumentLineDocument")
            x.element("ram:LineID", String(i + 1))
            if l.type == .debours {
                let detail = [l.fournisseur, l.referenceFournisseur.isEmpty ? "" : "facture \(l.referenceFournisseur)"]
                    .filter { !$0.isEmpty }.joined(separator: ", ")
                x.ouvrir("ram:IncludedNote")
                x.element("ram:Content", "Débours (art. 267 II 2° du CGI), hors chiffre d'affaires" + (detail.isEmpty ? "" : " : \(detail)"))
                x.fermer()
            } else if l.type == .frais {
                x.ouvrir("ram:IncludedNote"); x.element("ram:Content", "Frais refacturés"); x.fermer()
            }
            x.fermer()
            x.ouvrir("ram:SpecifiedTradeProduct")
            if !l.referenceArticle.isEmpty { x.element("ram:SellerAssignedID", l.referenceArticle) }
            x.element("ram:Name", l.designation)
            x.fermer()
            x.ouvrir("ram:SpecifiedLineTradeAgreement")
            x.ouvrir("ram:NetPriceProductTradePrice"); x.element("ram:ChargeAmount", prix(l.prixUnitaire)); x.fermer()
            x.fermer()
            x.ouvrir("ram:SpecifiedLineTradeDelivery")
            x.element("ram:BilledQuantity", quantite(l.quantite), attributs: [("unitCode", codeUnite(l.unite))])
            x.fermer()
            x.ouvrir("ram:SpecifiedLineTradeSettlement")
            x.ouvrir("ram:ApplicableTradeTax")
            x.element("ram:TypeCode", "VAT")
            x.element("ram:CategoryCode", "E")
            x.element("ram:RateApplicablePercent", "0")
            x.fermer()
            if l.remise != 0 {
                x.ouvrir("ram:SpecifiedTradeAllowanceCharge")
                x.ouvrir("ram:ChargeIndicator"); x.element("udt:Indicator", "false"); x.fermer()
                x.element("ram:ActualAmount", montant(l.remise))
                x.element("ram:Reason", "Remise")
                x.fermer()
            }
            x.ouvrir("ram:SpecifiedTradeSettlementLineMonetarySummation")
            x.element("ram:LineTotalAmount", montant(l.montant))
            x.fermer()
            x.fermer()
            x.fermer()
        }

        // Accord : vendeur, acheteur, références.
        x.ouvrir("ram:ApplicableHeaderTradeAgreement")
        partie(&x, "ram:SellerTradeParty", vendeur, estVendeur: true)
        partie(&x, "ram:BuyerTradeParty", acheteur, estVendeur: false)
        if !f.numeroBonCommande.isEmpty {
            x.ouvrir("ram:BuyerOrderReferencedDocument"); x.element("ram:IssuerAssignedID", f.numeroBonCommande); x.fermer()
        }
        if let n = f.devis?.numero {
            x.ouvrir("ram:ContractReferencedDocument"); x.element("ram:IssuerAssignedID", n); x.fermer()
        }
        x.fermer()

        // Livraison : lieu d'exécution s'il diffère, date de la prestation.
        x.ouvrir("ram:ApplicableHeaderTradeDelivery")
        let lieu = f.adresseExecution.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lieu.isEmpty {
            x.ouvrir("ram:ShipToTradeParty")
            x.element("ram:Name", acheteur.nom)
            x.ouvrir("ram:PostalTradeAddress")
            x.element("ram:LineOne", lieu.replacingOccurrences(of: "\n", with: ", "))
            x.element("ram:CountryID", "FR")
            x.fermer()
            x.fermer()
        }
        if f.finPrestation == nil && f.type != .acompte {
            x.ouvrir("ram:ActualDeliverySupplyChainEvent")
            x.date("ram:OccurrenceDateTime", f.debutPrestation)
            x.fermer()
        }
        x.fermer()

        // Règlement
        x.ouvrir("ram:ApplicableHeaderTradeSettlement")
        if !estAvoir { x.element("ram:PaymentReference", f.numero ?? "") }
        x.element("ram:InvoiceCurrencyCode", "EUR")
        let iban = e.iban.replacingOccurrences(of: " ", with: "").uppercased()
        if !estAvoir && !iban.isEmpty {
            x.ouvrir("ram:SpecifiedTradeSettlementPaymentMeans")
            x.element("ram:TypeCode", "58")              // virement SEPA
            x.element("ram:Information", "Virement, carte bancaire ou Wero")
            x.ouvrir("ram:PayeePartyCreditorFinancialAccount"); x.element("ram:IBANID", iban); x.fermer()
            let bic = e.bic.replacingOccurrences(of: " ", with: "").uppercased()
            if !bic.isEmpty {
                x.ouvrir("ram:PayeeSpecifiedCreditorFinancialInstitution"); x.element("ram:BICID", bic); x.fermer()
            }
            x.fermer()
        }
        x.ouvrir("ram:ApplicableTradeTax")
        x.element("ram:CalculatedAmount", montant(0))
        x.element("ram:TypeCode", "VAT")
        x.element("ram:ExemptionReason", mentionTVA)
        x.element("ram:BasisAmount", montant(t.total))
        x.element("ram:CategoryCode", "E")
        x.element("ram:ExemptionReasonCode", "VATEX-FR-FRANCHISE")
        x.element("ram:RateApplicablePercent", "0")
        x.fermer()
        if let fin = f.finPrestation, f.type != .acompte {
            x.ouvrir("ram:BillingSpecifiedPeriod")
            x.date("ram:StartDateTime", f.debutPrestation)
            x.date("ram:EndDateTime", fin)
            x.fermer()
        }
        x.ouvrir("ram:SpecifiedTradePaymentTerms")
        if estAvoir {
            x.element("ram:Description", "Avoir remboursé ou déduit d'un prochain règlement.")
        } else {
            x.element("ram:Description", f.delaiPaiementJours == 0 ? "Paiement à réception." : "Paiement à \(f.delaiPaiementJours) jours.")
            x.date("ram:DueDateDateTime", f.dateEcheance)
        }
        x.fermer()
        x.ouvrir("ram:SpecifiedTradeSettlementHeaderMonetarySummation")
        x.element("ram:LineTotalAmount", montant(t.total))
        x.element("ram:TaxBasisTotalAmount", montant(t.total))
        x.element("ram:TaxTotalAmount", montant(0), attributs: [("currencyID", "EUR")])
        x.element("ram:GrandTotalAmount", montant(t.total))
        if t.acomptes != 0 { x.element("ram:TotalPrepaidAmount", montant(t.acomptes)) }
        x.element("ram:DuePayableAmount", montant(t.netAPayer))
        x.fermer()
        for (numero, date) in referencesPrecedentes(f) {
            x.ouvrir("ram:InvoiceReferencedDocument")
            x.element("ram:IssuerAssignedID", numero)
            if let date {
                x.ouvrir("ram:FormattedIssueDateTime")
                x.element("qdt:DateTimeString", jour(date), attributs: [("format", "102")])
                x.fermer()
            }
            x.fermer()
        }
        x.fermer()

        x.fermer() // SupplyChainTradeTransaction
        x.fermer() // CrossIndustryInvoice
        return Data(x.texte.utf8)
    }

    // MARK: - Parties

    private static func partie(_ x: inout XML, _ balise: String, _ c: Coordonnees, estVendeur: Bool) {
        let siren = c.siren
        let a = c.adressePostale
        x.ouvrir(balise)
        x.element("ram:Name", c.nom)
        if siren.count == 9 || (estVendeur && !c.complementNom.isEmpty) {
            x.ouvrir("ram:SpecifiedLegalOrganization")
            if siren.count == 9 { x.element("ram:ID", siren, attributs: [("schemeID", "0002")]) }
            if estVendeur && !c.complementNom.isEmpty { x.element("ram:TradingBusinessName", c.complementNom) }
            x.fermer()
        }
        let contact = estVendeur ? "" : c.complementNom
        if !contact.isEmpty || !c.telephone.isEmpty || !c.email.isEmpty {
            x.ouvrir("ram:DefinedTradeContact")
            if !contact.isEmpty { x.element("ram:PersonName", contact) }
            if !c.telephone.isEmpty {
                x.ouvrir("ram:TelephoneUniversalCommunication"); x.element("ram:CompleteNumber", c.telephone); x.fermer()
            }
            if !c.email.isEmpty {
                x.ouvrir("ram:EmailURIUniversalCommunication"); x.element("ram:URIID", c.email); x.fermer()
            }
            x.fermer()
        }
        x.ouvrir("ram:PostalTradeAddress")
        if !a.codePostal.isEmpty { x.element("ram:PostcodeCode", a.codePostal) }
        if !a.ligne1.isEmpty { x.element("ram:LineOne", a.ligne1) }
        if !a.ligne2.isEmpty { x.element("ram:LineTwo", a.ligne2) }
        if !a.ville.isEmpty { x.element("ram:CityName", a.ville) }
        x.element("ram:CountryID", a.codePays)
        x.fermer()
        // Adresse électronique de facturation (schéma 0225) : celle de l'annuaire, à défaut le SIREN.
        if let adresse = c.adresseFacturation {
            x.ouvrir("ram:URIUniversalCommunication"); x.element("ram:URIID", adresse, attributs: [("schemeID", "0225")]); x.fermer()
        } else if !c.email.isEmpty {
            x.ouvrir("ram:URIUniversalCommunication"); x.element("ram:URIID", c.email, attributs: [("schemeID", "EM")]); x.fermer()
        }
        let tva = c.tvaIntracom.replacingOccurrences(of: " ", with: "").uppercased()
        if !tva.isEmpty {
            x.ouvrir("ram:SpecifiedTaxRegistration"); x.element("ram:ID", tva, attributs: [("schemeID", "VA")]); x.fermer()
        } else if estVendeur && siren.count == 9 {
            x.ouvrir("ram:SpecifiedTaxRegistration"); x.element("ram:ID", siren, attributs: [("schemeID", "FC")]); x.fermer()
        }
        x.fermer()
    }

    // MARK: - Mentions

    /// Mentions de la facture avec leur code de sujet (UNTDID 4451). La norme française attend
    /// exactement une note PMT (indemnité de recouvrement), PMD (pénalités) et AAB (escompte).
    static func notes(facture f: Facture, entreprise e: Entreprise, mentionTVA: String, acheteur: Coordonnees) -> [(String, String)] {
        var n: [(String, String)] = []
        if !f.objet.isEmpty { n.append(("Objet : \(f.objet)", "AAI")) }
        n.append((f.nature(defaut: f.categorieParDefaut(e)).mention, "AAI"))
        n.append((mentionTVA, "TXD"))
        let penalites = e.mentionPenalites.trimmingCharacters(in: .whitespaces)
        n.append((penalites.isEmpty ? "Pénalités de retard : trois fois le taux d'intérêt légal en vigueur." : penalites, "PMD"))
        n.append((acheteur.estProfessionnel
                  ? "Indemnité forfaitaire pour frais de recouvrement : 40 €."
                  : "Indemnité forfaitaire pour frais de recouvrement : sans objet (client particulier).", "PMT"))
        n.append(("Escompte pour paiement anticipé : néant.", "AAB"))
        switch f.type {
        case .avoir:
            n.append(("Cet avoir annule ou réduit la facture \(f.referenceOrigine).", "AAI"))
        case .acompte:
            n.append(("Acompte : il engage définitivement les deux parties et sera déduit de la facture de solde.", "AAI"))
        default:
            break
        }
        if f.lignes.contains(where: { $0.type == .debours }) { n.append((ContenuDocument.mentionDebours, "AAI")) }
        if !f.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n.append((f.notes, "AAI")) }
        return n
    }

    /// Factures antérieures citées : la facture corrigée par un avoir, les acomptes déduits d'un solde.
    static func referencesPrecedentes(_ f: Facture) -> [(String, Date?)] {
        switch f.type {
        case .avoir:
            if let o = f.factureOrigine, let n = o.numero { return [(n, o.dateEmission)] }
            let numero = f.referenceOrigine.components(separatedBy: " du ").first ?? f.referenceOrigine
            return numero.isEmpty ? [] : [(numero, nil)]
        case .solde:
            return f.acomptesDeduits.filter { !$0.numero.isEmpty }.map { ($0.numero, $0.date) }
        default:
            return []
        }
    }

    // MARK: - Formats

    /// Code d'unité UN/ECE Rec. 20 d'après l'unité saisie ; « C62 » (unité) par défaut.
    static func codeUnite(_ unite: String) -> String {
        let u = unite.trimmingCharacters(in: .whitespaces).lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
        switch u {
        case "h", "heure", "heures", "hr": return "HUR"
        case "j", "jour", "jours", "journee", "journees": return "DAY"
        case "demi-journee", "demi-journees": return "C62"
        case "mois": return "MON"
        case "an", "ans", "annee", "annees": return "ANN"
        case "semaine", "semaines": return "WEE"
        case "min", "minute", "minutes": return "MIN"
        default: return "C62"
        }
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    static func montant(_ v: Decimal) -> String { decimal(Montant.arrondi(v), decimales: 2) }

    static func prix(_ v: Decimal) -> String {
        decimal(Montant.arrondi(v, decimales: 4), decimales: 2)
    }

    static func quantite(_ v: Decimal) -> String {
        var entree = v, sortie = Decimal()
        NSDecimalRound(&sortie, &entree, 4, .plain)
        return decimal(sortie, decimales: 0)
    }

    /// Nombre au format XML (point décimal, sans séparateur de milliers), au moins `decimales` chiffres après la virgule.
    private static func decimal(_ v: Decimal, decimales: Int) -> String {
        var s = NSDecimalNumber(decimal: v).description(withLocale: posix)
        if decimales > 0 {
            let actuelles = s.firstIndex(of: ".").map { s.distance(from: $0, to: s.endIndex) - 1 } ?? -1
            if actuelles < 0 { s += "." + String(repeating: "0", count: decimales) }
            else if actuelles < decimales { s += String(repeating: "0", count: decimales - actuelles) }
        }
        return s
    }

    static func jour(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = posix
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: d)
    }
}

/// Petit rédacteur XML indenté, avec échappement des caractères spéciaux.
private struct XML {
    private(set) var texte = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    private var pile: [String] = []

    private var retrait: String { String(repeating: "  ", count: pile.count) }

    static func echapper(_ s: String) -> String {
        var r = ""
        for c in s.unicodeScalars {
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

    private static func attributs(_ a: [(String, String)]) -> String {
        a.map { " \($0.0)=\"\(echapper($0.1))\"" }.joined()
    }

    mutating func ouvrir(_ nom: String, attributs a: [(String, String)] = []) {
        texte += "\(retrait)<\(nom)\(Self.attributs(a))>\n"
        pile.append(nom)
    }

    mutating func fermer() {
        let nom = pile.removeLast()
        texte += "\(retrait)</\(nom)>\n"
    }

    mutating func element(_ nom: String, _ valeur: String, attributs a: [(String, String)] = []) {
        texte += "\(retrait)<\(nom)\(Self.attributs(a))>\(Self.echapper(valeur))</\(nom)>\n"
    }

    mutating func date(_ nom: String, _ d: Date) {
        ouvrir(nom)
        element("udt:DateTimeString", FacturXML.jour(d), attributs: [("format", "102")])
        fermer()
    }
}

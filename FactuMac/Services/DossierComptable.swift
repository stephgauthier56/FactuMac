import Foundation

/// Dossier comptable annuel : tout ce qu'il faut pour la déclaration de revenus
/// ou un contrôle, rangé dans un seul dossier.
///
///     Dossier comptable 2026/
///       Récapitulatif 2026.txt
///       Livre de recettes 2026.csv
///       Livre de recettes 2026.pdf
///       Registre des factures 2026.csv
///       Factures 2026/   (PDF figés à l'émission, factures et avoirs)
struct DossierComptable {
    let annee: Int
    let livre: LivreRecettes
    /// Factures et avoirs émis dans l'année, par numéro.
    let factures: [Facture]

    init(factures: [Facture], paiements: [Paiement], annee: Int, calendrier: Calendar = .current) {
        self.annee = annee
        livre = LivreRecettes(paiements: paiements, annee: annee, calendrier: calendrier)
        self.factures = factures
            .filter { $0.estEmise && calendrier.component(.year, from: $0.dateEmission) == annee }
            .sorted { ($0.numero ?? "", $0.dateEmission) < ($1.numero ?? "", $1.dateEmission) }
    }

    var nomDossier: String { "Dossier comptable \(annee)" }

    /// Numéros manquants ou en double dans les factures de l'année.
    var anomaliesNumerotation: [String] {
        Numerotation.anomalies(factures.compactMap(\.numero))
    }

    // MARK: Registre des factures (CSV, même format que le livre de recettes)

    func registreCSV() -> String {
        func champ(_ s: String) -> String {
            s.contains(";") || s.contains("\"") || s.contains("\n") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        func nombre(_ d: Decimal) -> String {
            Montant.arrondi(d).formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(Locale(identifier: "fr_FR")))
        }
        let titreCA = factures.contains { $0.nature(defaut: .liberal) != .services } ? "Ventes et prestations (CA)" : "Prestations (CA)"
        var lignes = ["Numéro;Date d'émission;Type;Client;\(titreCA);Débours;Total;Acomptes déduits;Net à payer;Encaissé;Reste dû;Facture d'origine"]
        var totalPrestations: Decimal = 0
        var totalDebours: Decimal = 0
        for f in factures {
            // Un avoir vient en déduction : ses montants sont négatifs pour que les totaux s'additionnent.
            let signe: Decimal = f.type == .avoir ? -1 : 1
            let t = f.totaux
            totalPrestations += signe * t.prestations
            totalDebours += signe * t.debours
            lignes.append([
                f.numero ?? "", ContenuDocument.date(f.dateEmission), f.type.libelle, champ(f.nomClient),
                nombre(signe * t.prestations), nombre(signe * t.debours), nombre(signe * t.total),
                nombre(t.acomptes), nombre(signe * t.netAPayer),
                f.type == .avoir ? "" : nombre(f.montantEncaisse), f.type == .avoir ? "" : nombre(f.resteDu),
                f.factureOrigine?.numero ?? "",
            ].joined(separator: ";"))
        }
        lignes.append(";;;Total \(annee);\(nombre(totalPrestations));\(nombre(totalDebours));\(nombre(totalPrestations + totalDebours));;;;;")
        return lignes.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Récapitulatif

    func recapitulatif(entreprise: Entreprise, le jour: Date = Date()) -> String {
        let nbAvoirs = factures.filter { $0.type == .avoir }.count
        let anomalies = anomaliesNumerotation
        let v = livre.ventilation
        // Sans recette, la case de l'activité principale est rappelée avec un montant nul.
        let aReporter = (v.categories.isEmpty ? [entreprise.activite] : v.categories)
            .map { "  Montant à reporter : \(Montant.texte(v[$0])), \($0.caseImpot(versementLiberatoire: entreprise.versementLiberatoire))." }
            .joined(separator: "\n")
        var texte = """
        DOSSIER COMPTABLE \(annee)
        \(entreprise.denominationLegale) · SIRET \(IdentifiantsEntreprise.formaterSIRET(entreprise.siret))
        Édité le \(ContenuDocument.date(jour)) avec FactuMac

        RECETTES (encaissements de l'année, source : livre de recettes)
          Chiffre d'affaires encaissé : \(Montant.texte(livre.total))
          Débours encaissés (hors chiffre d'affaires) : \(Montant.texte(livre.totalDebours))
          Nombre d'encaissements : \(livre.ecritures.count)

        DÉCLARATION DE REVENUS (2042-C-PRO)
        \(aReporter)
          Les débours ne se déclarent pas. Vérifiez le numéro de case dans la notice de l'année.

        FACTURATION
          Factures émises : \(factures.count - nbAvoirs) · Avoirs : \(nbAvoirs)

        """
        if factures.isEmpty {
            texte += "  Numérotation : aucune facture émise cette année.\n"
        } else if anomalies.isEmpty {
            texte += "  Numérotation : continue, de \(factures.first?.numero ?? "") à \(factures.last?.numero ?? "").\n"
        } else {
            texte += "  Numérotation : ANOMALIES à justifier\n" + anomalies.map { "    - \($0)\n" }.joined()
        }
        texte += """

        CONTENU DU DOSSIER
          Livre de recettes \(annee).csv et .pdf : encaissements dans l'ordre chronologique.
          Registre des factures \(annee).csv : factures et avoirs émis, par numéro.
          Factures \(annee) : les PDF tels qu'ils ont été émis.

        À conserver 10 ans.

        """
        return texte
    }

    // MARK: Assemblage

    static func nomFichierSur(_ nom: String) -> String {
        nom.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    @MainActor
    func dossier(entreprise: Entreprise) -> FileWrapper {
        func fichier(_ donnees: Data) -> FileWrapper { FileWrapper(regularFileWithContents: donnees) }
        func csv(_ texte: String) -> Data { Data([0xEF, 0xBB, 0xBF]) + Data(texte.utf8) }

        var pdfs: [String: FileWrapper] = [:]
        for f in factures {
            let contenu = ContenuDocument(facture: f, entreprise: entreprise)
            let donnees = f.pdf ?? RenduPDF.pdf(contenu)
            var nom = Self.nomFichierSur(contenu.nomFichier) + ".pdf"
            var n = 2
            while pdfs[nom] != nil {
                nom = Self.nomFichierSur(contenu.nomFichier) + " (\(n)).pdf"
                n += 1
            }
            pdfs[nom] = fichier(donnees)
        }
        let dossierFactures = FileWrapper(directoryWithFileWrappers: pdfs)

        let racine = FileWrapper(directoryWithFileWrappers: [
            "Récapitulatif \(annee).txt": fichier(Data(recapitulatif(entreprise: entreprise).utf8)),
            "Livre de recettes \(annee).csv": fichier(csv(livre.csv())),
            "Livre de recettes \(annee).pdf": fichier(livre.pdf(entreprise: entreprise)),
            "Registre des factures \(annee).csv": fichier(csv(registreCSV())),
            "Factures \(annee)": dossierFactures,
        ])
        racine.preferredFilename = nomDossier
        return racine
    }

    /// Écrit le dossier dans `parent`, sans écraser un dossier existant
    /// (« Dossier comptable 2026 (2) »…). Renvoie l'emplacement créé.
    @MainActor
    func ecrire(dans parent: URL, entreprise: Entreprise) throws -> URL {
        let gestionnaire = FileManager.default
        var url = parent.appendingPathComponent(nomDossier, isDirectory: true)
        var n = 2
        while gestionnaire.fileExists(atPath: url.path) {
            url = parent.appendingPathComponent("\(nomDossier) (\(n))", isDirectory: true)
            n += 1
        }
        try dossier(entreprise: entreprise).write(to: url, options: [], originalContentsURL: nil)
        return url
    }
}

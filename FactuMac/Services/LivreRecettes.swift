import SwiftUI
import SwiftData

/// Une écriture du livre de recettes, générée à partir d'un paiement.
struct EcritureRecette: Identifiable, Hashable {
    let id: PersistentIdentifier
    let date: Date
    let client: String
    let nature: String
    let recette: Decimal
    let ventilation: VentilationCA
    let debours: Decimal
    let mode: String
    let reference: String

    init(_ p: Paiement) {
        id = p.persistentModelID
        date = p.date
        client = p.facture?.nomClient ?? ""
        nature = p.nature
        recette = p.recette
        ventilation = p.ventilation
        debours = p.partDebours
        mode = p.mode.libelle
        let numero = p.facture?.numero ?? ""
        reference = p.estAnnulation ? "\(numero) – \(p.libelleAnnulation)" : numero
    }
}

/// Livre de recettes : chronologique, par date d'encaissement, débours suivis à part.
struct LivreRecettes {
    let annee: Int
    let ecritures: [EcritureRecette]

    init(paiements: [Paiement], annee: Int, calendrier: Calendar = .current) {
        self.annee = annee
        ecritures = paiements
            .filter { calendrier.component(.year, from: $0.date) == annee }
            .sorted { ($0.date, $0.dateSaisie) < ($1.date, $1.dateSaisie) }
            .map(EcritureRecette.init)
    }

    var total: Decimal { ecritures.reduce(0) { $0 + $1.recette } }
    var totalDebours: Decimal { ecritures.reduce(0) { $0 + $1.debours } }

    /// Recettes de l'année par catégorie d'activité.
    var ventilation: VentilationCA { ecritures.reduce(VentilationCA()) { $0 + $1.ventilation } }
    /// Vrai si une écriture au moins relève du BIC : le livre distingue alors ventes et prestations.
    var distingueActivites: Bool { ecritures.contains { $0.ventilation.comporteBIC } }

    struct Soustotal: Identifiable, Hashable {
        let libelle: String
        let recettes: Decimal
        let debours: Decimal
        var id: String { libelle }
    }

    func totaux(_ periodicite: PeriodiciteURSSAF, calendrier: Calendar = .current) -> [Soustotal] {
        PeriodeURSSAF.periodes(annee: annee, periodicite: periodicite, calendrier: calendrier).map { p in
            let e = ecritures.filter { p.contient($0.date) }
            return Soustotal(libelle: p.libelle, recettes: e.reduce(0) { $0 + $1.recette }, debours: e.reduce(0) { $0 + $1.debours })
        }
    }

    func totauxMensuels(calendrier: Calendar = .current) -> [Soustotal] { totaux(.mensuelle, calendrier: calendrier) }
    func totauxTrimestriels(calendrier: Calendar = .current) -> [Soustotal] { totaux(.trimestrielle, calendrier: calendrier) }

    // MARK: Export CSV (séparateur « ; », virgule décimale : s'ouvre directement dans Numbers ou Excel)

    func csv() -> String {
        func champ(_ s: String) -> String {
            s.contains(";") || s.contains("\"") || s.contains("\n") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        func nombre(_ d: Decimal) -> String {
            Montant.arrondi(d).formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(Locale(identifier: "fr_FR")))
        }
        let detail = distingueActivites
        func parts(_ v: VentilationCA) -> String {
            detail ? ";" + CategorieActivite.allCases.map { nombre(v[$0]) }.joined(separator: ";") : ""
        }
        var lignes = ["Date d'encaissement;Client;Nature;Recette;Débours (hors recettes);Mode de règlement;Référence"
                      + (detail ? ";" + CategorieActivite.allCases.map { "Dont \($0.libelleCourt)" }.joined(separator: ";") : "")]
        for e in ecritures {
            lignes.append([ContenuDocument.date(e.date), champ(e.client), e.nature, nombre(e.recette), nombre(e.debours),
                           e.mode, champ(e.reference)].joined(separator: ";") + parts(e.ventilation))
        }
        lignes.append(";;Total \(annee);\(nombre(total));\(nombre(totalDebours));;" + parts(ventilation))
        return lignes.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Export PDF

    @MainActor
    func pdf(entreprise: Entreprise) -> Data {
        let parPage = 34
        let blocs = stride(from: 0, to: max(ecritures.count, 1), by: parPage).map { Array(ecritures[$0..<min($0 + parPage, ecritures.count)]) }
        var pages: [AnyView] = blocs.enumerated().map { i, bloc in
            AnyView(PageLivreView(livre: self, entreprise: entreprise.denominationLegale, siret: entreprise.siret,
                                  ecritures: bloc, avecTotaux: false, page: i + 1, nombrePages: blocs.count + 1))
        }
        pages.append(AnyView(PageLivreView(livre: self, entreprise: entreprise.denominationLegale, siret: entreprise.siret,
                                           ecritures: [], avecTotaux: true, page: blocs.count + 1, nombrePages: blocs.count + 1)))
        return RenduPDF.pdf(pages: pages, titre: "Livre de recettes \(annee)", auteur: entreprise.denominationLegale)
    }
}

private struct PageLivreView: View {
    let livre: LivreRecettes
    let entreprise: String
    let siret: String
    let ecritures: [EcritureRecette]
    let avecTotaux: Bool
    let page: Int
    let nombrePages: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Livre de recettes \(String(livre.annee))").font(.system(size: 15, weight: .bold))
                Spacer()
                Text("\(entreprise) · SIRET \(IdentifiantsEntreprise.formaterSIRET(siret))").font(.system(size: 8))
            }
            if avecTotaux {
                totaux
            } else {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                    GridRow {
                        Text("Date"); Text("Client"); Text("Nature"); Text("Référence")
                        Text("Recette").gridColumnAlignment(.trailing); Text("Débours").gridColumnAlignment(.trailing); Text("Mode")
                    }
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(Color(white: 0.4))
                    ForEach(ecritures) { e in
                        GridRow {
                            Text(ContenuDocument.date(e.date))
                            Text(e.client).lineLimit(1)
                            Text(e.nature)
                            Text(e.reference).lineLimit(1)
                            Text(Montant.texte(e.recette))
                            Text(e.debours == 0 ? "" : Montant.texte(e.debours))
                            Text(e.mode)
                        }
                    }
                }
                .font(.system(size: 8))
                .monospacedDigit()
            }
            Spacer(minLength: 0)
            HStack {
                Text("Édité le \(ContenuDocument.date(Date())) avec FactuMac")
                Spacer()
                Text("Page \(page) / \(nombrePages)")
            }
            .font(.system(size: 7))
            .foregroundStyle(Color(white: 0.4))
        }
        .foregroundStyle(Color.black)
        .padding(36)
        .background(Color.white)
    }

    private var totaux: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Totaux").font(.system(size: 11, weight: .semibold))
            HStack(alignment: .top, spacing: 30) {
                tableau("Par mois", livre.totauxMensuels())
                tableau("Par trimestre", livre.totauxTrimestriels())
            }
            Text("Total des recettes \(String(livre.annee)) : \(Montant.texte(livre.total))").font(.system(size: 11, weight: .bold))
            if livre.distingueActivites {
                ForEach(livre.ventilation.categories) { c in
                    Text("dont \(c.libelle) : \(Montant.texte(livre.ventilation[c]))").font(.system(size: 9))
                }
            }
            Text("Débours encaissés (hors recettes) : \(Montant.texte(livre.totalDebours))").font(.system(size: 9))
        }
    }

    private func tableau(_ titre: String, _ lignes: [LivreRecettes.Soustotal]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
            GridRow {
                Text(titre); Text("Recettes").gridColumnAlignment(.trailing); Text("Débours").gridColumnAlignment(.trailing)
            }
            .font(.system(size: 8, weight: .semibold))
            ForEach(lignes) { l in
                GridRow {
                    Text(l.libelle)
                    Text(Montant.texte(l.recettes))
                    Text(l.debours == 0 ? "–" : Montant.texte(l.debours))
                }
            }
        }
        .font(.system(size: 8))
        .monospacedDigit()
    }
}

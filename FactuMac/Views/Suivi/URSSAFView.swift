import SwiftUI
import SwiftData

struct URSSAFView: View {
    @Environment(\.modelContext) private var contexte
    @Query private var entreprises: [Entreprise]
    @Query(sort: \Paiement.date) private var paiements: [Paiement]
    @Query private var declarations: [DeclarationURSSAF]
    @Query private var parametres: [ParametresFiscaux]

    @State private var annee = Calendar.current.component(.year, from: Date())
    @State private var aDeclarer: PeriodeURSSAF?
    @State private var reglages = false

    var body: some View {
        Group {
            if let entreprise = entreprises.first, let p = parametres.first(where: { $0.annee == annee }) {
                TableauURSSAF(entreprise: entreprise, parametres: p, annee: annee, paiements: paiements,
                              declarations: declarations, aDeclarer: $aDeclarer)
            } else {
                ProgressView()
            }
        }
        .onAppear(perform: preparer)
        .onChange(of: annee) { preparer() }
        .navigationTitle("Déclaration URSSAF")
        .toolbar {
            ToolbarItem {
                Picker("Année", selection: $annee) {
                    let courante = Calendar.current.component(.year, from: Date())
                    ForEach((courante - 3...courante + 1).reversed(), id: \.self) { Text(String($0)).tag($0) }
                }
            }
            ToolbarItem {
                Button { reglages = true } label: { Label("Taux et seuils", systemImage: "slider.horizontal.3") }
            }
        }
        .sheet(item: $aDeclarer) { periode in
            if let e = entreprises.first, let p = parametres.first(where: { $0.annee == annee }) {
                SaisieDeclarationView(periode: periode,
                                      calcul: CalculURSSAF(chiffreAffaires: CalculURSSAF.chiffreAffaires(paiements, periode: periode),
                                                           parametres: p, versementLiberatoire: e.versementLiberatoire),
                                      existante: declarations.first { $0.periode == periode.cle })
            }
        }
        .sheet(isPresented: $reglages) {
            if let p = parametres.first(where: { $0.annee == annee }) { ParametresFiscauxView(parametres: p) }
        }
    }

    private func preparer() {
        _ = Entreprise.courante(contexte)
        _ = ParametresFiscaux.pour(annee, contexte: contexte)
    }
}

private struct TableauURSSAF: View {
    @Bindable var entreprise: Entreprise
    let parametres: ParametresFiscaux
    let annee: Int
    let paiements: [Paiement]
    let declarations: [DeclarationURSSAF]
    @Binding var aDeclarer: PeriodeURSSAF?

    struct Ligne: Identifiable {
        let periode: PeriodeURSSAF
        let calcul: CalculURSSAF
        let declaration: DeclarationURSSAF?
        var id: String { periode.id }
    }

    /// Début d'activité : celui saisi, sinon le premier document émis ou encaissement.
    private var debutActivite: Date? {
        entreprise.dateDebutActivite ?? paiements.map(\.date).min()
    }

    private var lignes: [Ligne] {
        let debut = debutActivite.map { Calendar.current.startOfDay(for: $0) }
        return PeriodeURSSAF.periodes(annee: annee, periodicite: entreprise.periodiciteURSSAF)
            .filter { debut == nil || $0.fin > debut! }
            .map { p in
            Ligne(periode: p,
                  calcul: CalculURSSAF(chiffreAffaires: CalculURSSAF.chiffreAffaires(paiements, periode: p),
                                       parametres: parametres, versementLiberatoire: entreprise.versementLiberatoire),
                  declaration: declarations.first { $0.periode == p.cle })
        }
    }

    private var caAnnee: Decimal {
        paiements.filter { Calendar.current.component(.year, from: $0.date) == annee }.reduce(0) { $0 + $1.recette }
    }

    var body: some View {
        let lignes = lignes
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Déclaration", selection: $entreprise.periodiciteURSSAF) {
                        ForEach(PeriodiciteURSSAF.allCases) { Text($0.libelle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Toggle("Versement libératoire de l'impôt", isOn: $entreprise.versementLiberatoire)
                    Text("Taux \(annee) : cotisations \(pourcent(parametres.tauxCotisations)), formation \(pourcent(parametres.tauxCFP))\(entreprise.versementLiberatoire ? ", impôt \(pourcent(parametres.tauxVersementLiberatoire))" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let date = entreprise.dateDebutActivite {
                        DatePicker("Début d'activité", selection: Binding(get: { date }, set: { entreprise.dateDebutActivite = $0 }),
                                   displayedComponents: .date)
                            .fixedSize()
                    } else {
                        Button("Indiquer la date de début d'activité") {
                            entreprise.dateDebutActivite = paiements.map(\.date).min() ?? Date()
                        }
                        .help("Les périodes antérieures ne seront plus proposées à la déclaration")
                    }
                    if !parametres.verifie {
                        Label("Taux \(annee) repris de l'année précédente : à vérifier", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chiffre d'affaires encaissé \(String(annee)) : \(Montant.texte(caAnnee))").font(.headline).monospacedDigit()
                    Jauge(titre: "Franchise de TVA", valeur: caAnnee, seuil: parametres.seuilFranchiseTVA)
                    Jauge(titre: "Seuil majoré de TVA", valeur: caAnnee, seuil: parametres.seuilMajoreTVA)
                    Jauge(titre: "Plafond micro-entreprise", valeur: caAnnee, seuil: parametres.plafondMicro)
                    Jauge(titre: "Compte bancaire dédié", valeur: caAnnee, seuil: parametres.seuilCompteDedie)
                }
                .frame(maxWidth: 420)
            }
            .padding()

            Table(lignes) {
                TableColumn("Période") { l in Text(l.periode.libelle) }
                TableColumn("CA encaissé") { l in Text(Montant.texte(l.calcul.chiffreAffaires)).monospacedDigit() }
                    .width(ideal: 100)
                TableColumn("Cotisations") { l in Text(Montant.texte(l.calcul.cotisations)).monospacedDigit() }
                    .width(ideal: 95)
                TableColumn("Formation") { l in Text(Montant.texte(l.calcul.cfp)).monospacedDigit() }
                    .width(ideal: 80)
                TableColumn("Impôt") { l in
                    Text(entreprise.versementLiberatoire ? Montant.texte(l.calcul.impot) : "–").monospacedDigit()
                }
                .width(ideal: 80)
                TableColumn("À payer") { l in Text(Montant.texte(l.calcul.total)).monospacedDigit().bold() }
                    .width(ideal: 95)
                TableColumn("Échéance") { l in Text(l.periode.echeance, format: .dateTime.day().month().year()) }
                    .width(ideal: 90)
                TableColumn("État") { l in etat(l) }
                    .width(ideal: 150)
                TableColumn("") { l in
                    if l.periode.fin <= Date() {
                        Button(l.declaration == nil ? "Déclarer…" : "Modifier…") { aDeclarer = l.periode }
                    }
                }
                .width(ideal: 90)
            }

            Text("Le CA déclaré est le montant encaissé sur la période (débours exclus), arrondi à l'euro. Une période sans recette se déclare quand même à zéro. Déclaration sur autoentrepreneur.urssaf.fr ; enregistrez-la ici ensuite pour le suivi.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding()
        }
    }

    @ViewBuilder private func etat(_ l: Ligne) -> some View {
        let aujourdhui = Calendar.current.startOfDay(for: Date())
        if let d = l.declaration {
            Label("Déclarée le \(d.dateDeclaration.formatted(.dateTime.day().month()))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if l.periode.fin > Date() {
            Text(l.periode.debut > Date() ? "À venir" : "En cours").foregroundStyle(.secondary)
        } else if aujourdhui > l.periode.echeance {
            Label("En retard", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        } else {
            Label("À déclarer", systemImage: "clock").foregroundStyle(.orange)
        }
    }

    private func pourcent(_ d: Decimal) -> String {
        d.formatted(.number.locale(Locale(identifier: "fr_FR"))) + " %"
    }
}

private struct Jauge: View {
    let titre: String
    let valeur: Decimal
    let seuil: Decimal

    private var ratio: Double {
        guard seuil > 0 else { return 0 }
        return min(1, NSDecimalNumber(decimal: valeur / seuil).doubleValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(titre)
                Spacer()
                Text("\(Int(ratio * 100)) % de \(Montant.texte(seuil))").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            ProgressView(value: ratio)
                .tint(ratio >= 1 ? .red : ratio >= 0.85 ? .orange : .accentColor)
        }
    }
}

private struct SaisieDeclarationView: View {
    let periode: PeriodeURSSAF
    let calcul: CalculURSSAF
    let existante: DeclarationURSSAF?

    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer
    @State private var date = Date()
    @State private var ca: Decimal = 0
    @State private var paye: Decimal = 0
    @State private var notes = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(periode.libelle) {
                    LabeledContent("CA encaissé calculé", value: Montant.texte(calcul.chiffreAffaires))
                    LabeledContent("Cotisations estimées", value: Montant.texte(calcul.total))
                    LabeledContent("Date limite", value: periode.echeance.formatted(date: .long, time: .omitted))
                }
                .monospacedDigit()
                Section("Ce que vous avez déclaré") {
                    DatePicker("Déclaré le", selection: $date, displayedComponents: .date)
                    TextField("CA déclaré", value: $ca, format: Montant.style)
                    TextField("Montant payé", value: $paye, format: Montant.style)
                    TextField("Notes", text: $notes, prompt: Text("Ex. référence du télépaiement"))
                }
            }
            .formStyle(.grouped)
            HStack {
                if let existante {
                    Button("Supprimer", role: .destructive) {
                        contexte.delete(existante)
                        fermer()
                    }
                }
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    let d = existante ?? DeclarationURSSAF(periode: periode.cle)
                    if existante == nil { contexte.insert(d) }
                    d.dateDeclaration = date
                    d.caDeclare = ca
                    d.montantPaye = paye
                    d.notes = notes
                    fermer()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460)
        .onAppear {
            date = existante?.dateDeclaration ?? Date()
            ca = existante?.caDeclare ?? calcul.chiffreAffaires
            paye = existante?.montantPaye ?? calcul.total
            notes = existante?.notes ?? ""
        }
    }
}

private struct ParametresFiscauxView: View {
    @Bindable var parametres: ParametresFiscaux
    @Environment(\.dismiss) private var fermer

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Taux \(String(parametres.annee)) (en %)") {
                    TextField("Cotisations sociales (BNC)", value: $parametres.tauxCotisations, format: .number)
                    TextField("Formation professionnelle", value: $parametres.tauxCFP, format: .number)
                    TextField("Versement libératoire", value: $parametres.tauxVersementLiberatoire, format: .number)
                }
                Section("Seuils \(String(parametres.annee))") {
                    TextField("Franchise de TVA", value: $parametres.seuilFranchiseTVA, format: Montant.style)
                    TextField("Seuil majoré de TVA", value: $parametres.seuilMajoreTVA, format: Montant.style)
                    TextField("Plafond micro-entreprise", value: $parametres.plafondMicro, format: Montant.style)
                    TextField("Compte bancaire dédié", value: $parametres.seuilCompteDedie, format: Montant.style)
                }
                Section {
                    TextField("Prévenir à partir de (en %)", value: $parametres.pourcentageAlerteSeuil, format: .number)
                } header: {
                    Text("Alerte sur l'accueil")
                } footer: {
                    Text("L'accueil affiche une alerte quand le chiffre d'affaires encaissé atteint ce pourcentage de la franchise de TVA ou du plafond micro.")
                }
                Section {
                    Toggle("Valeurs vérifiées pour \(String(parametres.annee))", isOn: $parametres.verifie)
                } footer: {
                    Text("Ces valeurs changent par loi de finances : vérifiez-les chaque début d'année sur service-public.fr ou urssaf.fr.")
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Terminé") { fermer() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460)
    }
}

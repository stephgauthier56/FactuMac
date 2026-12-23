import SwiftUI
import SwiftData
import Charts

/// Tableau de bord d'accueil : recettes, plafonds, URSSAF, factures et devis qui demandent une action.
struct AccueilView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query private var entreprises: [Entreprise]
    @Query private var parametres: [ParametresFiscaux]
    @Query private var declarations: [DeclarationURSSAF]
    @Query(sort: \Paiement.date) private var paiements: [Paiement]
    @Query private var factures: [Facture]
    @Query private var devis: [Devis]

    @State private var nouveauClient = false
    @AppStorage(Preferences.modeDebutant) private var debutant = true

    private var tableau: TableauDeBord {
        TableauDeBord(paiements: paiements, factures: factures, devis: devis,
                      regles: ReglesRelance(entreprises.first))
    }

    /// Alertes de seuils de l'année en cours ; aucune tant que les paramètres de l'année ne sont pas chargés.
    private func alertes(_ t: TableauDeBord) -> [AlerteSeuil] {
        guard let p = parametres.first(where: { $0.annee == t.annee }) else { return [] }
        return t.alertesSeuils(p, activite: entreprises.first?.activite ?? .liberal)
    }

    var body: some View {
        // Un seul calcul du tableau de bord par affichage.
        let t = tableau
        Group {
            if debutant {
                AccueilSimple(tableau: t, entreprise: entreprises.first, declarations: declarations, alertes: alertes(t))
            } else {
                tableauComplet(t)
            }
        }
        .navigationTitle("Accueil")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Affichage", selection: $debutant) {
                    Text("Simple").tag(true)
                    Text("Complet").tag(false)
                }
                .pickerStyle(.segmented)
                .help("Simple : une question à la fois, parcours pas à pas. Complet : tableau de bord et formulaires détaillés.")
            }
            if !debutant {
                ToolbarItemGroup {
                    Button { nouveauClient = true } label: { Label("Nouveau client", systemImage: "person.badge.plus") }
                    Button { navigation.ouvrir(Creation.devis(contexte: contexte)) } label: { Label("Nouveau devis", systemImage: "doc.text") }
                    Button { navigation.ouvrir(Creation.facture(contexte: contexte)) } label: { Label("Nouvelle facture", systemImage: "doc.richtext") }
                }
            }
        }
        .sheet(isPresented: $nouveauClient) { ClientFormView(client: nil) }
        .onAppear {
            _ = Entreprise.courante(contexte)
            _ = ParametresFiscaux.pour(Calendar.current.component(.year, from: Date()), contexte: contexte)
        }
    }

    private func tableauComplet(_ t: TableauDeBord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let e = entreprises.first, !e.nom.isEmpty {
                    Text(salutation(e))
                        .font(.title2.weight(.semibold))
                }

                BandeauSeuils(alertes: alertes(t)) { navigation.rubrique = .urssaf }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16, alignment: .top)], spacing: 16) {
                    carteMois(t)
                    carteAnnee(t)
                    carteURSSAF(t)
                    carteEncaisser(t)
                }

                Carte(titre: "Recettes \(String(t.annee)) par mois", symbole: "chart.bar", action: { navigation.rubrique = .livreRecettes }) {
                    GraphiqueRecettes(donnees: t.recettesMensuelles, moisCourant: t.debutMois)
                        .frame(height: 160)
                        .padding(.top, 8)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                    listeRetards(t)
                    listeDevis(t)
                    if !t.devisAFacturer.isEmpty { listeAFacturer(t) }
                    if !t.brouillonsDevis.isEmpty || !t.brouillonsFactures.isEmpty { listeBrouillons(t) }
                }
            }
            .padding(20)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func salutation(_ e: Entreprise) -> String {
        let heure = Calendar.current.component(.hour, from: Date())
        let prenom = e.nom.split(separator: " ").first.map(String.init) ?? e.nom
        return (heure >= 18 ? "Bonsoir " : "Bonjour ") + prenom
    }

    // MARK: Cartes du haut

    private func carteMois(_ t: TableauDeBord) -> some View {
        let precedent = t.recettesMoisPrecedentADate
        let ecart = t.recettesMois - precedent
        return Carte(titre: "Encaissé ce mois-ci", symbole: "eurosign.circle", action: { navigation.rubrique = .livreRecettes }) {
            Valeur(Montant.texte(t.recettesMois))
            if precedent != 0 || t.recettesMois != 0 {
                Text(ecart >= 0 ? "+\(Montant.texte(ecart)) par rapport au mois dernier à date"
                                : "\(Montant.texte(ecart)) par rapport au mois dernier à date")
                    .font(.caption)
                    .foregroundStyle(ecart >= 0 ? .green : .secondary)
            }
        }
    }

    private func carteAnnee(_ t: TableauDeBord) -> some View {
        let p = parametres.first { $0.annee == t.annee }
        return Carte(titre: "Encaissé en \(String(t.annee))", symbole: "chart.line.uptrend.xyaxis", action: { navigation.rubrique = .urssaf }) {
            Valeur(Montant.texte(t.recettesAnnee))
            if let p {
                ForEach(GroupeSeuils.groupes(t.ventilationAnnee, parametres: p, activite: entreprises.first?.activite ?? .liberal)) { g in
                    JaugeSeuil(titre: "Franchise de TVA" + g.portee.suffixe, valeur: g.chiffreAffaires, seuil: g.franchiseTVA)
                    JaugeSeuil(titre: "Plafond micro" + g.portee.suffixe, valeur: g.chiffreAffaires, seuil: g.plafondMicro)
                }
            }
        }
    }

    @ViewBuilder private func carteURSSAF(_ t: TableauDeBord) -> some View {
        let e = entreprises.first
        let periodicite = e?.periodiciteURSSAF ?? .mensuelle
        let periode = t.prochaineDeclaration(periodicite: periodicite,
                                             declarees: Set(declarations.map(\.periode)),
                                             debutActivite: e?.dateDebutActivite)
        Carte(titre: "Prochaine déclaration URSSAF", symbole: "building.columns", action: { navigation.rubrique = .urssaf }) {
            if let periode, let p = ParametresFiscaux.existants(parametres, annee: calendrierAnnee(periode)) {
                let calcul = CalculURSSAF(ventilation: t.ventilation(sur: periode), parametres: p, entreprise: e)
                let terminee = periode.fin <= t.jour
                let retard = terminee && Calendar.current.startOfDay(for: t.jour) > periode.echeance
                Valeur(Montant.texte(calcul.total))
                Text("\(periode.libelle) · CA \(Montant.texte(calcul.chiffreAffaires))\(terminee ? "" : " à ce jour")")
                    .font(.caption).foregroundStyle(.secondary)
                Label(retard ? "En retard : échéance le \(periode.echeance.formatted(date: .long, time: .omitted))"
                             : "À déclarer avant le \(periode.echeance.formatted(date: .long, time: .omitted))",
                      systemImage: retard ? "exclamationmark.triangle.fill" : "calendar")
                    .font(.caption)
                    .foregroundStyle(retard ? .red : terminee ? .orange : .secondary)
            } else {
                Text("Aucune période à déclarer").foregroundStyle(.secondary)
            }
        }
    }

    private func calendrierAnnee(_ p: PeriodeURSSAF) -> Int { Calendar.current.component(.year, from: p.debut) }

    private func carteEncaisser(_ t: TableauDeBord) -> some View {
        Carte(titre: "À encaisser", symbole: "tray.and.arrow.down", action: { navigation.rubrique = .paiements }) {
            Valeur(Montant.texte(t.totalDu))
            Text(t.aEncaisser.isEmpty ? "Tout est encaissé"
                 : "\(t.aEncaisser.count) facture\(t.aEncaisser.count > 1 ? "s" : "")")
                .font(.caption).foregroundStyle(.secondary)
            if t.totalRetard > 0 {
                Label("dont \(Montant.texte(t.totalRetard)) en retard", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    // MARK: Listes d'actions

    private func listeRetards(_ t: TableauDeBord) -> some View {
        Carte(titre: "Factures en retard", symbole: "clock.badge.exclamationmark") {
            if t.enRetard.isEmpty {
                Text("Aucune facture en retard").foregroundStyle(.secondary)
            }
            ForEach(t.enRetard.prefix(6)) { f in
                LigneAction(titre: "\(f.numero ?? "") · \(f.nomClient)",
                            detail: "échue le \(f.dateEcheance.formatted(.dateTime.day().month()))" + (f.resumeRelances.map { ", \($0)" } ?? ""),
                            montant: f.resteDu, alerte: true) { navigation.ouvrir(f) }
            }
            if t.enRetard.count > 6 { Plus(nombre: t.enRetard.count - 6) { navigation.rubrique = .paiements } }
        }
    }

    private func listeDevis(_ t: TableauDeBord) -> some View {
        Carte(titre: "Devis en attente de réponse", symbole: "paperplane") {
            if t.devisARelancer.isEmpty {
                Text("Aucun devis en attente").foregroundStyle(.secondary)
            }
            ForEach(t.devisARelancer.prefix(6)) { d in
                let expire = d.estExpire(au: t.jour)
                LigneAction(titre: "\(d.numero ?? "") · \(d.nomClient)",
                            detail: expire ? "expiré, à relancer" : "envoyé le \(d.dateEmission.formatted(.dateTime.day().month()))",
                            montant: d.totaux.total, alerte: expire) { navigation.ouvrir(d) }
            }
            if t.devisARelancer.count > 6 { Plus(nombre: t.devisARelancer.count - 6) { navigation.rubrique = .devis } }
        }
    }

    private func listeAFacturer(_ t: TableauDeBord) -> some View {
        Carte(titre: "Devis acceptés à facturer", symbole: "checkmark.seal") {
            ForEach(t.devisAFacturer.prefix(6)) { d in
                LigneAction(titre: "\(d.numero ?? "") · \(d.nomClient)",
                            detail: d.facturesAcompteEmises.isEmpty ? "accepté" : "acompte facturé, solde à faire",
                            montant: d.totaux.total) { navigation.ouvrir(d) }
            }
            if t.devisAFacturer.count > 6 { Plus(nombre: t.devisAFacturer.count - 6) { navigation.rubrique = .devis } }
        }
    }

    private func listeBrouillons(_ t: TableauDeBord) -> some View {
        Carte(titre: "Brouillons à terminer", symbole: "pencil.and.list.clipboard") {
            ForEach(t.brouillonsDevis.prefix(4)) { d in
                LigneAction(titre: "Devis · \(d.nomClient)", detail: d.objet, montant: d.totaux.total) { navigation.ouvrir(d) }
            }
            ForEach(t.brouillonsFactures.prefix(4)) { f in
                LigneAction(titre: "\(f.type.libelle)\(f.recurrence == nil ? "" : " récurrente") · \(f.nomClient)", detail: f.objet, montant: f.totaux.netAPayer) { navigation.ouvrir(f) }
            }
        }
    }
}

extension ParametresFiscaux {
    /// Paramètres d'une année parmi ceux déjà chargés, sans en créer.
    static func existants(_ liste: [ParametresFiscaux], annee: Int) -> ParametresFiscaux? {
        liste.first { $0.annee == annee } ?? liste.min { abs($0.annee - annee) < abs($1.annee - annee) }
    }
}

// MARK: - Éléments

/// Carte du tableau de bord ; cliquable quand une action est fournie.
private struct Carte<Contenu: View>: View {
    let titre: String
    let symbole: String
    let action: (() -> Void)?
    let contenu: () -> Contenu

    @State private var survol = false

    init(titre: String, symbole: String, action: (() -> Void)? = nil, @ViewBuilder contenu: @escaping () -> Contenu) {
        self.titre = titre
        self.symbole = symbole
        self.action = action
        self.contenu = contenu
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(titre, systemImage: symbole)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            contenu()
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(survol && action != nil ? Color.accentColor.opacity(0.5) : Color.secondary.opacity(0.15))
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { survol = $0 }
        .onTapGesture { action?() }
    }
}

private struct Valeur: View {
    let texte: String
    init(_ texte: String) { self.texte = texte }

    var body: some View {
        Text(texte)
            .font(.title.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct JaugeSeuil: View {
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
                Text("\(Int(ratio * 100)) % de \(Montant.texte(seuil))").monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ProgressView(value: ratio)
                .controlSize(.small)
                .tint(ratio >= 1 ? .red : ratio >= 0.85 ? .orange : .accentColor)
        }
    }
}

private struct LigneAction: View {
    let titre: String
    let detail: String
    let montant: Decimal
    var alerte = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(titre).lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(alerte ? .red : .secondary).lineLimit(1)
                    }
                }
                Spacer()
                Text(Montant.texte(montant)).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}

private struct Plus: View {
    let nombre: Int
    let action: () -> Void

    var body: some View {
        Button("et \(nombre) autre\(nombre > 1 ? "s" : "")…", action: action)
            .buttonStyle(.link)
            .font(.caption)
    }
}

private struct GraphiqueRecettes: View {
    let donnees: [(mois: Date, recettes: Decimal)]
    let moisCourant: Date

    var body: some View {
        Chart(donnees, id: \.mois) { d in
            BarMark(x: .value("Mois", d.mois, unit: .month),
                    y: .value("Recettes", NSDecimalNumber(decimal: d.recettes).doubleValue))
                .foregroundStyle(d.mois == moisCourant ? Color.accentColor : Color.accentColor.opacity(0.45))
                .cornerRadius(3)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel {
                    if let n = v.as(Double.self) { Text(n, format: .number.notation(.compactName)) + Text(" €") }
                }
            }
        }
    }
}

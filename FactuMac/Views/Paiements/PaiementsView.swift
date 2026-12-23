import SwiftUI
import SwiftData

/// Rubrique Paiements : factures à encaisser et derniers encaissements.
struct PaiementsView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(filter: #Predicate<Facture> { $0.estEmise }, sort: \Facture.dateEmission) private var factures: [Facture]
    @Query(sort: \Paiement.date, order: .reverse) private var paiements: [Paiement]

    @Query private var entreprises: [Entreprise]

    @State private var saisie: Facture?
    @State private var releve = false
    @State private var erreur: AlerteErreur?
    @State private var selectionFactures: Set<Facture.ID> = []

    private var aEncaisser: [Facture] { Facture.aEncaisser(factures) }

    var body: some View {
        // Calculés une seule fois par affichage.
        let aEncaisser = aEncaisser
        let totalDu = aEncaisser.reduce(Decimal(0)) { $0 + $1.resteDu }
        let totalRetard = aEncaisser.filter { $0.statutReglement() == .enRetard }.reduce(Decimal(0)) { $0 + $1.resteDu }
        let regles = ReglesRelance(entreprises.first)
        VSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 24) {
                    Indicateur(titre: "À encaisser", valeur: Montant.texte(totalDu))
                    Indicateur(titre: "Dont en retard", valeur: Montant.texte(totalRetard), alerte: totalRetard > 0)
                    Spacer()
                }
                .padding()
                Table(aEncaisser, selection: $selectionFactures) {
                    TableColumn("Facture") { f in Text(f.numero ?? "").monospacedDigit() }
                        .width(ideal: 110)
                    TableColumn("Client") { f in Text(f.nomClient) }
                    TableColumn("Échéance") { f in Text(f.dateEcheance, format: .dateTime.day().month().year()) }
                        .width(ideal: 90)
                    TableColumn("Reste dû") { f in Text(Montant.texte(f.resteDu)).monospacedDigit() }
                        .width(ideal: 100)
                    TableColumn("Statut") { f in BadgeReglement(statut: f.statutReglement()) }
                        .width(ideal: 130)
                    TableColumn("Relance") { f in
                        if let date = f.prochaineRelance(regles) {
                            let due = f.estARelancer(regles)
                            Text(due ? "À faire" : "le \(date.formatted(.dateTime.day().month()))")
                                .foregroundStyle(due ? .red : .secondary)
                                .help(f.resumeRelances.map { "Facture \($0)" } ?? "Jamais relancée")
                        }
                    }
                    .width(ideal: 80)
                    TableColumn("") { f in
                        Button("Encaisser…") { saisie = f }
                    }
                    .width(ideal: 100)
                }
                .contextMenu(forSelectionType: Facture.ID.self) { ids in
                    if let f = facture(ids) {
                        Button("Encaisser…") { saisie = f }
                        Button("Relancer par e-mail…") { relancer(f) }
                            .disabled(f.statutReglement() != .enRetard || f.pdf == nil)
                        Button("Ouvrir la facture") { navigation.ouvrir(f) }
                    }
                } primaryAction: { ids in
                    if let f = facture(ids) { saisie = f }
                }
                .overlay {
                    if aEncaisser.isEmpty {
                        ContentUnavailableView("Tout est encaissé", systemImage: "checkmark.circle",
                                               description: Text("Aucune facture émise n'attend de paiement."))
                    }
                }
            }
            .frame(minHeight: 220)

            VStack(alignment: .leading, spacing: 0) {
                Text("Derniers encaissements").font(.headline).padding([.horizontal, .top])
                List(paiements.prefix(50)) { p in
                    LignePaiement(paiement: p)
                }
            }
            .frame(minHeight: 160)
        }
        .navigationTitle("Paiements")
        .toolbar {
            ToolbarItem {
                Button { releve = true } label: { Label("Importer un relevé…", systemImage: "square.and.arrow.down") }
                    .help("Lit un relevé bancaire OFX ou CSV et propose les factures réglées par virement ou Wero")
            }
        }
        .sheet(item: $saisie) { f in
            SaisiePaiementView(facture: f)
        }
        .sheet(isPresented: $releve) { ImportReleveView() }
        .alert("Relance impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }

    private func relancer(_ f: Facture) {
        do { try EnvoiCourriel.relancer(facture: f, entreprise: .courante(contexte)) }
        catch { erreur = AlerteErreur(message: error.localizedDescription) }
    }

    private func facture(_ ids: Set<Facture.ID>) -> Facture? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return aEncaisser.first { $0.id == id }
    }
}

struct Indicateur: View {
    let titre: String
    let valeur: String
    var alerte = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titre).font(.caption).foregroundStyle(.secondary)
            Text(valeur).font(.title2.weight(.semibold)).monospacedDigit()
                .foregroundStyle(alerte ? .red : .primary)
        }
    }
}

struct LignePaiement: View {
    let paiement: Paiement

    var body: some View {
        HStack {
            Image(systemName: icone)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(paiement.nature) · \(paiement.facture?.numero ?? "") · \(paiement.facture?.nomClient ?? "")")
                Text([paiement.date.formatted(date: .abbreviated, time: .omitted), paiement.mode.libelle,
                      paiement.reference, paiement.libelleAnnulation, paiement.estAnnule ? "annulé" : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Montant.texte(paiement.montant))
                .monospacedDigit()
                .strikethrough(paiement.estAnnule)
                .foregroundStyle(paiement.montant < 0 ? .red : .primary)
        }
    }

    private var icone: String {
        switch paiement.mode {
        case .virement: "building.columns"
        case .carte: "creditcard"
        case .wero: "iphone"
        }
    }
}

struct BadgeReglement: View {
    let statut: StatutReglement

    var body: some View {
        Text(statut.libelle)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }

    private var couleur: Color {
        switch statut {
        case .brouillon, .avoir: .secondary
        case .aPayer: .blue
        case .partielle: .orange
        case .payee: .green
        case .enRetard: .red
        }
    }
}

/// Saisie d'un encaissement (ou d'un remboursement pour un avoir).
struct SaisiePaiementView: View {
    let facture: Facture
    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer

    @State private var date = Date()
    @State private var montant: Decimal = 0
    @State private var mode: ModePaiement = .virement
    @State private var reference = ""
    @State private var erreur: String?

    private var estRemboursement: Bool { facture.type == .avoir }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent(estRemboursement ? "Avoir" : "Facture", value: "\(facture.numero ?? "") · \(facture.nomClient)")
                    if !estRemboursement {
                        LabeledContent("Reste dû", value: Montant.texte(facture.resteDu))
                    }
                }
                Section {
                    DatePicker(estRemboursement ? "Remboursé le" : "Encaissé le", selection: $date, in: ...Date(), displayedComponents: .date)
                    TextField("Montant", value: $montant, format: Montant.style)
                    Picker("Mode", selection: $mode) {
                        ForEach(ModePaiement.allCases) { Text($0.libelle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Référence (facultatif)", text: $reference, prompt: Text("Ex. libellé du virement"))
                } footer: {
                    if facture.totaux.debours != 0 {
                        Text("Part de débours, hors recettes : \(Montant.texte(Paiement.partDebours(montant: montant, facture: facture)))")
                    }
                }
                if let erreur {
                    Text(erreur).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") { enregistrer() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(montant <= 0)
            }
            .padding()
        }
        .frame(width: 480)
        .onAppear {
            montant = estRemboursement ? facture.totaux.netAPayer : facture.resteDu
        }
    }

    private func enregistrer() {
        do {
            try Encaissement.enregistrer(montant, sur: facture, le: date, mode: mode, reference: reference, contexte: contexte)
            fermer()
        } catch {
            erreur = error.localizedDescription
        }
    }
}

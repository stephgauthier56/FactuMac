import SwiftUI
import SwiftData

/// Édition des lignes d'un devis ou d'une facture brouillon.
struct LignesEditeur: View {
    let lignes: [Ligne]
    let client: Client?
    let ajouter: (TypeLigne) -> Void
    let supprimer: (Ligne) -> Void
    let deplacer: (Ligne, Int) -> Void

    @State private var mandats = false
    @State private var aide = false
    @Query(sort: \Article.reference) private var articles: [Article]
    @Query(sort: \Achat.date, order: .reverse) private var achats: [Achat]

    var body: some View {
        Section {
            if lignes.isEmpty {
                Text("Aucune ligne. Ajoutez une prestation pour commencer.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(lignes.enumerated()), id: \.element.id) { index, ligne in
                LigneLigne(ligne: ligne, client: client, articles: articles, achats: achats,
                           peutMonter: index > 0, peutDescendre: index < lignes.count - 1,
                           supprimer: { supprimer(ligne) },
                           deplacer: { deplacer(ligne, $0) })
            }
        } header: {
            HStack {
                Text("Lignes")
                Button {
                    aide = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .help("Frais refacturés ou débours ?")
                .popover(isPresented: $aide, arrowEdge: .bottom) {
                    Text("Les frais refacturés (achat à votre nom) entrent dans le chiffre d'affaires.\n\nUn débours exige une facture du fournisseur au nom du client et un mandat signé ; il est exclu du CA et des cotisations.")
                        .font(.callout)
                        .frame(width: 320, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding()
                }
                Spacer()
                Menu {
                    Button("Prestation") { ajouter(.prestation) }
                    Button("Frais refacturés (dans le CA)") { ajouter(.frais) }
                    Button("Débours (hors CA, au nom du client)") { ajouter(.debours) }
                    Divider()
                    Button("Mandats de débours du client…") { mandats = true }
                        .disabled(client == nil)
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .sheet(isPresented: $mandats) {
            if let client { MandatsView(client: client) }
        }
    }
}

private struct LigneLigne: View {
    @Bindable var ligne: Ligne
    let client: Client?
    let articles: [Article]
    let achats: [Achat]
    let peutMonter: Bool
    let peutDescendre: Bool
    let supprimer: () -> Void
    let deplacer: (Int) -> Void

    @State private var versCatalogue: EditionArticle?
    @Query private var entreprises: [Entreprise]

    private var mandatsClient: [MandatDebours] {
        (client?.mandats ?? []).sorted { $0.dateSignature > $1.dateSignature }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Picker("Type", selection: $ligne.type) {
                    ForEach(TypeLigne.allCases) { Text($0.libelle(pour: ligne.categorie ?? entreprises.first?.activite ?? .liberal)).tag($0) }
                }
                .labelsHidden()
                .frame(width: 140)
                TextField("Référence", text: $ligne.referenceArticle, prompt: Text("Réf."))
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .monospaced()
                    .frame(width: 90)
                    .textInputSuggestions {
                        ForEach(Catalogue.suggestions(ligne.referenceArticle, parmi: articles)) { a in
                            SuggestionArticle(article: a).textInputCompletion(a.reference)
                        }
                    }
                    .onChange(of: ligne.referenceArticle) { _, texte in
                        if let a = Catalogue.exact(texte, parmi: articles), Catalogue.normaliser(texte) == Catalogue.normaliser(a.reference) {
                            ligne.appliquer(a)
                        }
                    }
                    .help("Référence catalogue : tapez quelques lettres pour retrouver un article")
                TextField("Désignation", text: $ligne.designation, prompt: Text("Désignation, ou recherche dans le catalogue"))
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .textInputSuggestions {
                        if ligne.referenceArticle.isEmpty {
                            ForEach(Catalogue.suggestions(ligne.designation, parmi: articles)) { a in
                                SuggestionArticle(article: a).textInputCompletion(a.designation)
                            }
                        }
                    }
                    .onChange(of: ligne.designation) { _, texte in
                        if let a = Catalogue.exact(texte, parmi: articles), ligne.referenceArticle != a.reference {
                            ligne.appliquer(a)
                        }
                    }
                Menu {
                    Button("Monter") { deplacer(-1) }.disabled(!peutMonter)
                    Button("Descendre") { deplacer(1) }.disabled(!peutDescendre)
                    Divider()
                    Button("Enregistrer dans le catalogue…") { versCatalogue = EditionArticle(article: nil, ligne: ligne) }
                        .disabled(ligne.designation.isEmpty || articles.contains { $0.reference == ligne.referenceArticle })
                    if ligne.type != .prestation {
                        Divider()
                        let proposes = RegistreAchats.aReprendre(pour: ligne, client: client, parmi: achats)
                        Menu("Reprendre un achat du registre") {
                            ForEach(proposes) { a in
                                Button("\(ContenuDocument.date(a.date)) · \(a.fournisseur) · \(a.designation) · \(Montant.texte(a.montant))") {
                                    ligne.reprendre(a)
                                }
                            }
                        }
                        .disabled(proposes.isEmpty)
                        if ligne.achat != nil {
                            Button("Détacher l'achat") { ligne.achat = nil }
                        }
                    }
                    Divider()
                    Button("Supprimer la ligne", role: .destructive, action: supprimer)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 8) {
                if ligne.type == .debours {
                    TextField("Fournisseur", text: $ligne.fournisseur, prompt: Text("Fournisseur"))
                        .labelsHidden().multilineTextAlignment(.leading)
                    TextField("N° facture fournisseur", text: $ligne.referenceFournisseur, prompt: Text("N° de sa facture"))
                        .labelsHidden().multilineTextAlignment(.leading)
                    champ("Montant") {
                        TextField("Montant", value: $ligne.prixUnitaire, format: Montant.style)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 95)
                            .help("Montant exact de la facture du fournisseur")
                    }
                } else {
                    champ("Qté") {
                        TextField("Qté", value: $ligne.quantite, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 55)
                    }
                    TextField("Unité", text: $ligne.unite, prompt: Text("unité"))
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .frame(width: 70)
                    champ("Prix HT") {
                        TextField("Prix", value: $ligne.prixUnitaire, format: Montant.style)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 95)
                    }
                    champ("Remise") {
                        TextField("Remise", value: $ligne.remise, format: Montant.style)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 85)
                    }
                    .opacity(ligne.remise == 0 ? 0.6 : 1)
                }
                Spacer(minLength: 8)
                Text(Montant.texte(ligne.montant))
                    .monospacedDigit()
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .fixedSize()
            }
            .font(.callout)
            .padding(.leading, 148)

            if ligne.type.entreDansLeCA, let e = entreprises.first, ChoixActivite.estUtile(ligne.categorie, entreprise: e) {
                ChoixActivite(categorieRaw: $ligne.categorieRaw, entreprise: e)
                    .font(.callout)
                    .padding(.leading, 148)
            }

            if ligne.type != .prestation, let achat = ligne.achat {
                Label("Achat du \(ContenuDocument.date(achat.date)) chez \(achat.fournisseur)\(achat.aUnJustificatif ? "" : " · sans justificatif")",
                      systemImage: "cart")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 148)
            }

            if ligne.type == .debours {
                HStack(spacing: 8) {
                    Picker("Mandat", selection: $ligne.mandat) {
                        Text("Aucun mandat").tag(MandatDebours?.none)
                        ForEach(mandatsClient) { Text($0.libelle).tag(MandatDebours?.some($0)) }
                    }
                    .frame(maxWidth: 300)
                    Toggle("Facture au nom du client", isOn: $ligne.justificatifAuNomDuClient)
                }
                .font(.callout)
                .padding(.leading, 148)
            }
        }
        .padding(.vertical, 2)
        .sheet(item: $versCatalogue) { e in
            ArticleFormView(article: nil, ligne: e.ligne)
        }
    }
}

private extension LigneLigne {
    func champ<C: View>(_ libelle: String, @ViewBuilder contenu: () -> C) -> some View {
        HStack(spacing: 4) {
            Text(libelle).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            contenu().labelsHidden()
        }
    }
}

/// Catégorie d'activité d'une ligne ou d'un article ; proposée seulement en activité mixte.
struct ChoixActivite: View {
    @Binding var categorieRaw: String
    let entreprise: Entreprise

    static func estUtile(_ categorie: CategorieActivite?, entreprise: Entreprise) -> Bool {
        entreprise.activiteMixte || (categorie != nil && categorie != entreprise.activite)
    }

    var body: some View {
        Picker("Activité", selection: Binding(
            get: { CategorieActivite(rawValue: categorieRaw) ?? entreprise.activite },
            set: { categorieRaw = $0.rawValue }
        )) {
            ForEach(CategorieActivite.allCases) { Text($0.libelle).tag($0) }
        }
        .frame(maxWidth: 380)
        .help("Décide du taux URSSAF et du seuil appliqués à cette ligne")
    }
}

/// Une proposition d'article dans l'autocomplétion.
private struct SuggestionArticle: View {
    let article: Article

    var body: some View {
        Text("\(Text(article.reference).monospaced().foregroundStyle(.secondary))  \(article.designation)  \(Text(Montant.texte(article.prixUnitaire)).foregroundStyle(.secondary))")
            .lineLimit(1)
            .fixedSize()
    }
}

/// Mandats par lesquels un client autorise des achats en son nom.
struct MandatsView: View {
    let client: Client
    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer

    private var mandats: [MandatDebours] {
        client.mandats.sorted { $0.dateSignature > $1.dateSignature }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(mandats) { mandat in
                        MandatLigne(mandat: mandat) {
                            contexte.delete(mandat)
                        }
                    }
                    Button("Nouveau mandat") {
                        let m = MandatDebours(client: client, nature: "Hébergement et licences", plafond: 500)
                        contexte.insert(m)
                    }
                } header: {
                    Text("Mandats de débours – \(client.nomAffiche)")
                } footer: {
                    Text("Le mandat écrit, signé par le client, précise la nature des achats autorisés et un montant maximum. Conservez-en une copie.")
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Terminé") { fermer() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(minWidth: 620, minHeight: 360)
    }
}

private struct MandatLigne: View {
    @Bindable var mandat: MandatDebours
    let supprimer: () -> Void

    var body: some View {
        HStack {
            TextField("Nature", text: $mandat.nature, prompt: Text("Nature des achats"))
                .labelsHidden()
            DatePicker("Signé le", selection: $mandat.dateSignature, displayedComponents: .date)
                .labelsHidden()
                .frame(width: 110)
            TextField("Plafond", value: $mandat.plafond, format: Montant.style)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 95)
            Text("utilisé \(Montant.texte(mandat.montantConsomme))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing)
            Button(role: .destructive, action: supprimer) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(!mandat.lignes.isEmpty)
            .help(mandat.lignes.isEmpty ? "Supprimer" : "Ce mandat est utilisé par des lignes")
        }
    }
}

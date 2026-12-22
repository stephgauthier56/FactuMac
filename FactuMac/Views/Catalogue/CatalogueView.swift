import SwiftUI
import SwiftData

struct CatalogueView: View {
    @Environment(\.modelContext) private var contexte
    @Query(sort: \Article.reference) private var articles: [Article]
    @Query private var entreprises: [Entreprise]

    @State private var selection: Set<Article.ID> = []
    @State private var recherche = ""
    @State private var archives = false
    @State private var edition: EditionArticle?
    @State private var aSupprimer: [Article] = []

    private var filtres: [Article] {
        let t = recherche.trimmingCharacters(in: .whitespaces)
        return articles.filter { (archives || !$0.archive) && (t.isEmpty || $0.correspond(a: t) || $0.notes.localizedCaseInsensitiveContains(t)) }
    }

    var body: some View {
        Table(filtres, selection: $selection) {
            TableColumn("Référence") { a in
                Text(a.reference).monospaced().foregroundStyle(a.archive ? .secondary : .primary)
            }
            .width(ideal: 100)
            TableColumn("Désignation") { a in
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.designation)
                    if !a.notes.isEmpty { Text(a.notes).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            TableColumn("Type") { a in
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.type.libelle(pour: a.categorie ?? activite))
                    if a.type.entreDansLeCA, entreprises.first?.activiteMixte == true {
                        Text((a.categorie ?? activite).libelleCourt).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .width(ideal: 120)
            TableColumn("Unité") { a in Text(a.unite) }
                .width(ideal: 70)
            TableColumn("Prix HT") { a in Text(Montant.texte(a.prixUnitaire)).monospacedDigit() }
                .width(ideal: 100)
            TableColumn("") { a in
                if a.archive { Text("Archivé").font(.caption).foregroundStyle(.secondary) }
            }
            .width(ideal: 60)
        }
        .contextMenu(forSelectionType: Article.ID.self) { ids in
            if let a = unique(ids) {
                Button("Modifier…") { edition = EditionArticle(article: a) }
                Button("Dupliquer…") { edition = EditionArticle(article: nil, modele: a) }
                Button(a.archive ? "Réactiver" : "Archiver") { a.archive.toggle() }
            }
            if !ids.isEmpty {
                Divider()
                Button("Supprimer…", role: .destructive) { aSupprimer = articles.filter { ids.contains($0.id) } }
            }
        } primaryAction: { ids in
            if let a = unique(ids) { edition = EditionArticle(article: a) }
        }
        .overlay {
            if articles.isEmpty {
                ContentUnavailableView {
                    Label("Catalogue vide", systemImage: "shippingbox")
                } description: {
                    Text("Ajoutez vos prestations et frais habituels : ils seront proposés pendant la saisie des devis et factures.")
                } actions: {
                    Button("Nouvel article") { edition = EditionArticle(article: nil) }
                }
            } else if filtres.isEmpty {
                ContentUnavailableView.search(text: recherche)
            }
        }
        .searchable(text: $recherche, prompt: "Référence, désignation…")
        .navigationTitle("Catalogue")
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $archives) { Label("Afficher les archivés", systemImage: "archivebox") }
                    .help("Afficher les articles archivés")
            }
            ToolbarItem {
                Button { edition = EditionArticle(article: nil) } label: { Label("Nouvel article", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(item: $edition) { e in
            ArticleFormView(article: e.article, modele: e.modele)
        }
        .confirmationDialog(aSupprimer.count > 1 ? "Supprimer ces \(aSupprimer.count) articles ?" : "Supprimer cet article ?",
                            isPresented: Binding(get: { !aSupprimer.isEmpty }, set: { if !$0 { aSupprimer = [] } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                for a in aSupprimer { contexte.delete(a) }
                selection.removeAll()
                aSupprimer = []
            }
        } message: {
            Text("Les devis et factures déjà saisis gardent leurs lignes. Pour ne plus proposer un article sans le perdre, archivez-le plutôt.")
        }
    }

    private var activite: CategorieActivite { entreprises.first?.activite ?? .liberal }

    private func unique(_ ids: Set<Article.ID>) -> Article? {
        guard ids.count == 1, let id = ids.first else { return nil }
        return articles.first { $0.id == id }
    }
}

struct EditionArticle: Identifiable {
    let id = UUID()
    let article: Article?
    var modele: Article? = nil
    /// Ligne à rattacher à l'article créé.
    var ligne: Ligne? = nil
}

/// Création ou modification d'un article. `modele` préremplit une création ;
/// `ligne` préremplit depuis une ligne de document, qui est ensuite rattachée à l'article.
struct ArticleFormView: View {
    let article: Article?
    var modele: Article? = nil
    var ligne: Ligne? = nil

    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer
    @Query private var articles: [Article]
    @Query private var entreprises: [Entreprise]

    @State private var reference = ""
    @State private var designation = ""
    @State private var type: TypeLigne = .prestation
    @State private var categorieRaw = ""
    @State private var unite = ""
    @State private var prix: Decimal = 0
    @State private var notes = ""
    @State private var referenceModifiee = false

    private var probleme: String? {
        Catalogue.probleme(reference: reference, designation: designation, pour: article, parmi: articles)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Référence", text: $reference)
                        .monospaced()
                        .onChange(of: reference) { _, nouvelle in
                            if nouvelle != Catalogue.referenceSuivante(type, parmi: articles) { referenceModifiee = true }
                        }
                    TextField("Désignation", text: $designation, axis: .vertical)
                        .lineLimit(1...3)
                    Picker("Type", selection: $type) {
                        ForEach(TypeLigne.allCases) { Text($0.libelle(pour: CategorieActivite(rawValue: categorieRaw) ?? entreprises.first?.activite ?? .liberal)).tag($0) }
                    }
                    .onChange(of: type) { _, nouveau in
                        if article == nil && !referenceModifiee { reference = Catalogue.referenceSuivante(nouveau, parmi: articles) }
                    }
                    if type.entreDansLeCA, let e = entreprises.first, ChoixActivite.estUtile(CategorieActivite(rawValue: categorieRaw), entreprise: e) {
                        ChoixActivite(categorieRaw: $categorieRaw, entreprise: e)
                    }
                    TextField("Unité", text: $unite, prompt: Text("Ex. heure, jour, forfait, mois"))
                    TextField(type == .debours ? "Montant habituel" : "Prix unitaire HT", value: $prix, format: Montant.style)
                    TextField("Notes internes", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                } footer: {
                    if let probleme, !(reference.isEmpty && designation.isEmpty) {
                        Text(probleme).foregroundStyle(.red)
                    } else if article != nil {
                        Text("Modifier un article ne change pas les devis et factures déjà saisis.")
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer", action: enregistrer)
                    .keyboardShortcut(.defaultAction)
                    .disabled(probleme != nil)
            }
            .padding()
        }
        .frame(width: 480)
        .onAppear(perform: charger)
    }

    private func charger() {
        if let a = article ?? modele {
            designation = a.designation
            type = a.type
            categorieRaw = a.categorieRaw
            unite = a.unite
            prix = a.prixUnitaire
            notes = a.notes
        } else if let l = ligne {
            designation = l.designation
            type = l.type
            categorieRaw = l.categorieRaw
            unite = l.unite
            prix = l.prixUnitaire
        }
        if let article {
            reference = article.reference
            referenceModifiee = true
        } else {
            reference = Catalogue.referenceSuivante(type, parmi: articles)
            referenceModifiee = false
        }
    }

    private func enregistrer() {
        guard probleme == nil else { return }
        let a = article ?? Article()
        if article == nil { contexte.insert(a) }
        a.reference = Catalogue.normaliser(reference)
        a.designation = designation.trimmingCharacters(in: .whitespacesAndNewlines)
        a.type = type
        a.categorieRaw = categorieRaw
        a.unite = unite.trimmingCharacters(in: .whitespaces)
        a.prixUnitaire = prix
        a.notes = notes
        ligne?.referenceArticle = a.reference
        fermer()
    }
}

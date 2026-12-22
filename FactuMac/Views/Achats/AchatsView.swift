import SwiftUI
import AppKit
import SwiftData
import UniformTypeIdentifiers

/// Registre des achats : dépenses, justificatifs, et suivi de ce qui reste à refacturer.
struct AchatsView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Achat.date, order: .reverse) private var achats: [Achat]

    @Query private var entreprises: [Entreprise]

    @State private var annee: Int? = Calendar.current.component(.year, from: Date())
    @State private var filtre: Filtre = .tous
    @State private var recherche = ""
    @State private var selection: Set<Achat.ID> = []
    @State private var edition: EditionAchat?
    @State private var aSupprimer: [Achat] = []
    @State private var erreur: String?

    enum Filtre: String, CaseIterable, Identifiable {
        case tous, aVerifier, aRefacturer, debours, frais, interne, sansJustificatif
        var id: Self { self }
        var libelle: String {
            switch self {
            case .tous: "Tous"
            case .aVerifier: "Reçus à vérifier"
            case .aRefacturer: "À refacturer"
            case .debours: "Débours"
            case .frais: "Refacturés"
            case .interne: "Pour mon activité"
            case .sansJustificatif: "Sans justificatif"
            }
        }

        func garde(_ a: Achat) -> Bool {
            switch self {
            case .tous: true
            case .aVerifier: a.aVerifier
            case .aRefacturer: a.etatRefacturation == .aRefacturer || a.etatRefacturation == .enCours
            case .debours: a.destination == .debours
            case .frais: a.destination == .frais
            case .interne: a.destination == .interne
            case .sansJustificatif: !a.aUnJustificatif
            }
        }
    }

    private var annees: [Int] {
        let courante = Calendar.current.component(.year, from: Date())
        let presentes = Set(achats.map { Calendar.current.component(.year, from: $0.date) })
        return Array(presentes.union([courante])).sorted(by: >)
    }

    private var filtres: [Achat] {
        let t = recherche.trimmingCharacters(in: .whitespaces)
        return achats.filter { a in
            (annee == nil || Calendar.current.component(.year, from: a.date) == annee)
                && filtre.garde(a)
                && (t.isEmpty || a.correspond(a: t))
        }
    }

    var body: some View {
        let liste = filtres
        VStack(spacing: 0) {
            Table(liste, selection: $selection) {
                TableColumn("Date") { a in Text(a.date, format: .dateTime.day().month().year()) }
                    .width(ideal: 85)
                TableColumn("Fournisseur") { a in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(a.fournisseur.isEmpty ? "—" : a.fournisseur)
                            if a.superpdpID > 0 {
                                Image(systemName: a.aVerifier ? "envelope.badge" : "envelope")
                                    .foregroundStyle(a.aVerifier ? .orange : .secondary)
                                    .help(a.aVerifier ? "Reçue par Super PDP : catégorie et destination à vérifier" : "Reçue par Super PDP")
                            }
                        }
                        if !a.numeroFacture.isEmpty {
                            Text(a.numeroFacture).font(.caption).monospaced().foregroundStyle(.secondary)
                        }
                    }
                }
                .width(ideal: 130)
                TableColumn("Désignation") { a in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.designation)
                        Text(a.categorie.libelle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                TableColumn("Pour") { a in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.destination.libelleCourt)
                        if let c = a.client { Text(c.nomAffiche).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                .width(ideal: 120)
                TableColumn("Montant") { a in Text(Montant.texte(a.montant)).monospacedDigit() }
                    .width(ideal: 90)
                TableColumn("Refacturation") { a in EtatAchat(achat: a) }
                    .width(ideal: 120)
                TableColumn("Pièce") { a in
                    if a.aUnJustificatif {
                        Button { ouvrirJustificatif(a) } label: { Image(systemName: "paperclip") }
                            .buttonStyle(.borderless)
                            .help("Ouvrir \(RegistreAchats.nomFichier(a))")
                    } else {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                            .help("Pas de justificatif")
                    }
                }
                .width(ideal: 45)
            }
            .contextMenu(forSelectionType: Achat.ID.self) { ids in
                let choisis = achats.filter { ids.contains($0.id) }
                if let a = choisis.first, choisis.count == 1 {
                    Button("Modifier…") { edition = EditionAchat(achat: a) }
                    Button("Dupliquer…") { edition = EditionAchat(achat: nil, modele: a) }
                    if a.aUnJustificatif { Button("Ouvrir le justificatif") { ouvrirJustificatif(a) } }
                    if let f = a.facturesEmises.first, let n = f.numero { Button("Ouvrir la facture \(n)") { navigation.ouvrir(f) } }
                }
                if peutRefacturer(choisis) {
                    Divider()
                    Button(choisis.count > 1 ? "Refacturer ces \(choisis.count) achats…" : "Refacturer…") { refacturer(choisis) }
                }
                if !choisis.isEmpty {
                    Divider()
                    Button("Supprimer…", role: .destructive) { aSupprimer = choisis }
                }
            } primaryAction: { ids in
                if ids.count == 1, let a = achats.first(where: { ids.contains($0.id) }) { edition = EditionAchat(achat: a) }
            }
            .overlay {
                if achats.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun achat", systemImage: "cart")
                    } description: {
                        Text("Notez ici vos dépenses avec leur facture : hébergements et licences à refacturer, abonnements, matériel.")
                    } actions: {
                        Button("Nouvel achat") { edition = EditionAchat(achat: nil) }
                    }
                } else if liste.isEmpty {
                    ContentUnavailableView("Aucun achat ne correspond", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            Divider()
            if entreprises.first?.activite == .vente || entreprises.first?.activiteMixte == true {
                Text("Le registre des achats est obligatoire pour la vente de marchandises : notez chaque achat avec sa facture.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
            BarreTotaux(totaux: RegistreAchats.totaux(liste))
        }
        .searchable(text: $recherche, prompt: "Fournisseur, désignation, client…")
        .navigationTitle("Registre des achats")
        .toolbar {
            ToolbarItem {
                Picker("Année", selection: $annee) {
                    Text("Toutes les années").tag(Int?.none)
                    ForEach(annees, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
                }
                .help("Année")
            }
            ToolbarItem {
                Picker("Afficher", selection: $filtre) {
                    ForEach(Filtre.allCases) { Text($0.libelle).tag($0) }
                }
                .help("Filtrer les achats")
            }
            ToolbarItem {
                Button {
                    refacturer(achats.filter { selection.contains($0.id) })
                } label: {
                    Label("Refacturer", systemImage: "arrow.uturn.forward.circle")
                }
                .disabled(!peutRefacturer(achats.filter { selection.contains($0.id) }))
                .help("Créer une facture brouillon qui reprend les achats choisis")
            }
            ToolbarItem {
                Button { edition = EditionAchat(achat: nil) } label: { Label("Nouvel achat", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(item: $edition) { e in
            AchatFormView(achat: e.achat, modele: e.modele)
        }
        .confirmationDialog(aSupprimer.count > 1 ? "Supprimer ces \(aSupprimer.count) achats ?" : "Supprimer cet achat ?",
                            isPresented: Binding(get: { !aSupprimer.isEmpty }, set: { if !$0 { aSupprimer = [] } }),
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                for a in aSupprimer { contexte.delete(a) }
                selection.removeAll()
                aSupprimer = []
            }
        } message: {
            Text("Le justificatif enregistré est supprimé avec l'achat. Les factures qui l'ont refacturé gardent leurs lignes.")
        }
        .alert("Impossible d'ouvrir le justificatif", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur ?? "")
        }
    }

    /// Même client pour tous, et rien de déjà refacturé ni d'interne.
    private func peutRefacturer(_ choisis: [Achat]) -> Bool {
        guard !choisis.isEmpty else { return false }
        guard choisis.allSatisfy({ $0.etatRefacturation == .aRefacturer }) else { return false }
        let clients = Set(choisis.map { $0.client.map { ObjectIdentifier($0) } })
        return clients.count == 1
    }

    private func refacturer(_ choisis: [Achat]) {
        guard peutRefacturer(choisis), let f = RegistreAchats.refacturer(choisis, contexte: contexte) else { return }
        navigation.ouvrir(f)
    }

    private func ouvrirJustificatif(_ a: Achat) {
        do { try Justificatif.ouvrir(a) } catch { erreur = error.localizedDescription }
    }
}

struct EditionAchat: Identifiable {
    let id = UUID()
    let achat: Achat?
    var modele: Achat? = nil
}

private struct EtatAchat: View {
    let achat: Achat

    var body: some View {
        let etat = achat.etatRefacturation
        HStack(spacing: 4) {
            switch etat {
            case .sansObjet:
                Text("—").foregroundStyle(.secondary)
            case .aRefacturer:
                Text(etat.libelle).foregroundStyle(.orange)
            case .enCours:
                Text(etat.libelle).foregroundStyle(.secondary)
            case .refacture:
                Text(achat.facturesEmises.compactMap(\.numero).first ?? etat.libelle).foregroundStyle(.green)
            }
            if achat.destination == .debours && !achat.auNomDuClient {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
                    .help("La facture du fournisseur doit être au nom du client pour un débours")
            }
        }
        .font(.callout)
    }
}

private struct BarreTotaux: View {
    let totaux: RegistreAchats.Totaux

    var body: some View {
        HStack(spacing: 18) {
            valeur("Total", totaux.total, gras: true)
            valeur("Débours", totaux.debours)
            valeur("Refacturés", totaux.frais)
            valeur("Activité", totaux.interne)
            Spacer()
            if totaux.aRefacturer != 0 {
                valeur("Reste à refacturer", totaux.aRefacturer).foregroundStyle(.orange)
            }
            if totaux.sansJustificatif > 0 {
                Label(totaux.sansJustificatif > 1 ? "\(totaux.sansJustificatif) sans justificatif" : "1 sans justificatif",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func valeur(_ libelle: String, _ montant: Decimal, gras: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(libelle).foregroundStyle(.secondary)
            Text(Montant.texte(montant)).monospacedDigit().fontWeight(gras ? .semibold : .regular)
        }
    }
}

/// Ouverture et import des pièces justificatives.
enum Justificatif {
    static let types: [UTType] = [.pdf, .image]

    /// Copie la pièce dans un dossier temporaire et l'ouvre avec l'app par défaut (Aperçu).
    static func ouvrir(_ achat: Achat) throws {
        guard let data = achat.justificatif else { return }
        try ouvrir(data, nom: RegistreAchats.nomFichier(achat))
    }

    static func ouvrir(_ data: Data, nom: String) throws {
        let dossier = FileManager.default.temporaryDirectory.appending(path: "Justificatifs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let url = dossier.appending(path: nom.replacingOccurrences(of: "/", with: "-"))
        try data.write(to: url, options: .atomic)
        NSWorkspace.shared.open(url)
    }

    /// Lit un fichier choisi ou déposé par l'utilisateur.
    static func lire(_ url: URL) throws -> (Data, String) {
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        return (try Data(contentsOf: url), url.lastPathComponent)
    }
}

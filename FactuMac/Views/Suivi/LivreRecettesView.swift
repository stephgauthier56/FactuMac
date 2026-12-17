import SwiftUI
import AppKit
import SwiftData
import UniformTypeIdentifiers

struct LivreRecettesView: View {
    @Environment(\.modelContext) private var contexte
    @Query(sort: \Paiement.date) private var paiements: [Paiement]
    @Query(filter: #Predicate<Facture> { $0.estEmise }) private var factures: [Facture]

    @State private var annee = Calendar.current.component(.year, from: Date())
    @State private var exportCSV = false
    @State private var exportPDF = false
    @State private var trimestriel = false
    @State private var erreurDossier: String?

    private var livre: LivreRecettes { LivreRecettes(paiements: paiements, annee: annee) }

    private var annees: [Int] {
        let courante = Calendar.current.component(.year, from: Date())
        let presentes = Set(paiements.map { Calendar.current.component(.year, from: $0.date) })
        return Array(presentes.union([courante])).sorted(by: >)
    }

    var body: some View {
        let livre = livre
        HSplitView {
            Table(livre.ecritures) {
                TableColumn("Date") { e in Text(e.date, format: .dateTime.day().month().year()) }
                    .width(ideal: 90)
                TableColumn("Client") { e in Text(e.client) }
                TableColumn("Nature") { e in Text(e.nature) }
                    .width(ideal: 100)
                TableColumn("Recette") { e in
                    Text(Montant.texte(e.recette)).monospacedDigit()
                        .foregroundStyle(e.recette < 0 ? .red : .primary)
                }
                .width(ideal: 100)
                TableColumn("Débours") { e in
                    if e.debours != 0 { Text(Montant.texte(e.debours)).monospacedDigit().foregroundStyle(.secondary) }
                }
                .width(ideal: 90)
                TableColumn("Mode") { e in Text(e.mode) }
                    .width(ideal: 100)
                TableColumn("Référence") { e in Text(e.reference) }
            }
            .overlay {
                if livre.ecritures.isEmpty {
                    ContentUnavailableView("Aucune recette en \(String(annee))", systemImage: "book.closed",
                                           description: Text("Les encaissements saisis dans Paiements apparaissent ici, à leur date de réception."))
                }
            }
            .frame(minWidth: 390)

            Form {
                Section {
                    LabeledContent("Recettes \(String(annee))") {
                        Text(Montant.texte(livre.total)).bold()
                    }
                    LabeledContent("Débours encaissés (hors recettes)", value: Montant.texte(livre.totalDebours))
                }
                Section {
                    Picker("Totaux", selection: $trimestriel) {
                        Text("Par mois").tag(false)
                        Text("Par trimestre").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    ForEach(trimestriel ? livre.totauxTrimestriels() : livre.totauxMensuels()) { t in
                        LabeledContent(t.libelle, value: Montant.texte(t.recettes))
                            .foregroundStyle(t.recettes == 0 ? .secondary : .primary)
                    }
                }
                .monospacedDigit()
                Section {
                    Text("Le livre est généré à partir des encaissements : il est chronologique et ne se modifie pas. Une erreur se corrige en annulant l'encaissement depuis la facture. Conservation : 10 ans.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 380)
        }
        .navigationTitle("Livre de recettes")
        .toolbar {
            ToolbarItem {
                Picker("Année", selection: $annee) {
                    ForEach(annees, id: \.self) { Text(String($0)).tag($0) }
                }
            }
            ToolbarItem {
                Menu {
                    Button("Exporter en CSV…") { exportCSV = true }
                    Button("Exporter en PDF…") { exportPDF = true }
                    Divider()
                    Button("Dossier comptable complet…") { exporterDossier() }
                } label: {
                    Label("Exporter", systemImage: "square.and.arrow.up")
                }
            }
        }
        .fileExporter(isPresented: $exportCSV, document: FichierTexte(texte: livre.csv()), contentType: .commaSeparatedText,
                      defaultFilename: "Livre de recettes \(annee).csv") { _ in }
        .fileExporter(isPresented: $exportPDF, document: FichierPDF(donnees: exportPDF ? livre.pdf(entreprise: .courante(contexte)) : Data()),
                      contentType: .pdf, defaultFilename: "Livre de recettes \(annee).pdf") { _ in }
        .alert("Export impossible", isPresented: Binding(get: { erreurDossier != nil }, set: { if !$0 { erreurDossier = nil } })) {
            Button("OK") { erreurDossier = nil }
        } message: {
            Text(erreurDossier ?? "")
        }
    }

    /// Choix d'un dossier, puis création de « Dossier comptable AAAA » dedans,
    /// affiché ensuite dans le Finder.
    private func exporterDossier() {
        let panneau = NSOpenPanel()
        panneau.canChooseDirectories = true
        panneau.canChooseFiles = false
        panneau.canCreateDirectories = true
        panneau.allowsMultipleSelection = false
        panneau.prompt = "Exporter ici"
        panneau.message = "Où créer le dossier comptable \(String(annee)) ? Il contiendra le récapitulatif, le livre de recettes, le registre des factures et les PDF des factures."
        guard panneau.runModal() == .OK, let parent = panneau.url else { return }
        let dossier = DossierComptable(factures: factures, paiements: paiements, annee: annee)
        do {
            let url = try dossier.ecrire(dans: parent, entreprise: .courante(contexte))
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            erreurDossier = error.localizedDescription
        }
    }
}

struct FichierTexte: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .plainText] }
    var texte: String

    init(texte: String) { self.texte = texte }

    init(configuration: ReadConfiguration) throws {
        texte = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        // BOM UTF-8 : Excel reconnaît ainsi les accents.
        FileWrapper(regularFileWithContents: Data([0xEF, 0xBB, 0xBF]) + Data(texte.utf8))
    }
}

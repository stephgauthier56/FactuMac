import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// Affiche un PDF (document émis archivé, ou aperçu d'un brouillon).
struct ApercuPDF: NSViewRepresentable {
    let donnees: Data

    /// Retient le PDF affiché, pour ne le recharger que s'il change.
    final class Coordinator { var donnees: Data? }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let vue = PDFView()
        vue.autoScales = true
        vue.displayMode = .singlePageContinuous
        vue.backgroundColor = .windowBackgroundColor
        return vue
    }

    func updateNSView(_ vue: PDFView, context: Context) {
        guard context.coordinator.donnees != donnees else { return }
        context.coordinator.donnees = donnees
        vue.document = PDFDocument(data: donnees)
    }
}

/// Fichier PDF à enregistrer avec le panneau « Enregistrer ».
struct FichierPDF: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var donnees: Data

    init(donnees: Data) { self.donnees = donnees }

    init(configuration: ReadConfiguration) throws {
        donnees = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: donnees)
    }
}

/// Fenêtre d'aperçu avec export.
struct FeuilleApercu: View {
    let donnees: Data
    let nomFichier: String
    @Environment(\.dismiss) private var fermer
    @State private var export = false

    var body: some View {
        VStack(spacing: 0) {
            ApercuPDF(donnees: donnees)
            Divider()
            HStack {
                Button("Enregistrer le PDF…") { export = true }
                Spacer()
                Button("Fermer") { fermer() }.keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(minWidth: 640, minHeight: 760)
        .fileExporter(isPresented: $export, document: FichierPDF(donnees: donnees), contentType: .pdf,
                      defaultFilename: nomFichier) { _ in }
    }
}

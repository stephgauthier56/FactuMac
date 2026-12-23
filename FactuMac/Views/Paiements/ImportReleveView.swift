import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Import d'un relevé bancaire : lecture du fichier, propositions de pointage, validation.
struct ImportReleveView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?
    @Query(filter: #Predicate<Facture> { $0.estEmise }) private var factures: [Facture]
    @Query private var paiements: [Paiement]

    /// Une opération du relevé et ce que l'utilisateur en décide.
    private struct Ligne: Identifiable {
        let operation: OperationBancaire
        let avis: Rapprochement.Avis
        var facture: Facture?
        var mode: ModePaiement
        var retenue: Bool

        var id: String { operation.id }
        var depasse: Bool { facture.map { operation.montant > $0.resteDu } ?? false }
        var estPointable: Bool { facture != nil && !depasse }
    }

    @State private var lignes: [Ligne] = []
    @State private var nomFichier = ""
    @State private var choixFichier = false
    @State private var survol = false
    @State private var erreur: String?
    @State private var bilan: Rapprochement.Bilan?

    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText]
        + ["ofx", "qfx"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Importer un relevé bancaire").font(.title2.weight(.semibold))
            if let bilan {
                resultat(bilan)
            } else if lignes.isEmpty {
                zoneFichier
            } else {
                propositions
            }
            HStack {
                if bilan == nil && !lignes.isEmpty {
                    Button("Autre fichier…") { choixFichier = true }
                }
                Spacer()
                if bilan == nil {
                    Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                    Button(libelleValidation) { pointer() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(retenues.isEmpty)
                } else {
                    Button("Terminé") { fermer() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 860, height: 560)
        .fileImporter(isPresented: $choixFichier, allowedContentTypes: Self.types) { resultat in
            if case .success(let url) = resultat { lire(url) }
        }
        .alert("Relevé non importé", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur ?? "")
        }
    }

    private var retenues: [Ligne] { lignes.filter { $0.retenue && $0.estPointable } }

    private var libelleValidation: String {
        let n = retenues.count
        return n == 0 ? "Pointer" : "Pointer \(n) encaissement\(n > 1 ? "s" : "")"
    }

    // MARK: Fichier

    private var zoneFichier: some View {
        VStack(spacing: 10) {
            Image(systemName: "building.columns").font(.largeTitle).foregroundStyle(.secondary)
            Text("Dépose ici le relevé téléchargé sur le site de ta banque")
            Text("Format OFX de préférence (parfois appelé « Money »), ou CSV. Le fichier est lu sur ce Mac, et n'est ni conservé ni envoyé.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Choisir un fichier…") { choixFichier = true }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            .foregroundStyle(survol ? Color.accentColor : Color.secondary.opacity(0.4)))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            lire(url)
            return true
        } isTargeted: { survol = $0 }
    }

    private func lire(_ url: URL) {
        do {
            let operations = try ReleveBancaire.lire(url)
            nomFichier = url.lastPathComponent
            lignes = Rapprochement.propositions(operations, factures: factures, paiements: paiements).map { p in
                Ligne(operation: p.operation, avis: p.avis,
                      facture: p.avis == .sur || p.avis == .aVerifier || p.avis == .depasse ? p.facture : nil,
                      mode: p.operation.mode, retenue: p.avis == .sur)
            }
        } catch {
            erreur = error.localizedDescription
        }
    }

    // MARK: Propositions

    @ViewBuilder private var propositions: some View {
        let aEncaisser = Facture.aEncaisser(factures)
        Text("\(nomFichier) : \(lignes.count) somme\(lignes.count > 1 ? "s" : "") reçue\(lignes.count > 1 ? "s" : ""). Seules les lignes cochées seront pointées ; vérifie celles marquées « À vérifier ».")
            .font(.callout)
            .foregroundStyle(.secondary)
        List($lignes) { $ligne in
            HStack(spacing: 12) {
                Toggle("Pointer", isOn: $ligne.retenue)
                    .labelsHidden()
                    .disabled(!ligne.estPointable)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ligne.operation.libelle.isEmpty ? "Sans libellé" : ligne.operation.libelle).lineLimit(1)
                        .help(ligne.operation.libelle)
                    HStack(spacing: 6) {
                        Text(ligne.operation.date, format: .dateTime.day().month().year())
                        Text(ligne.avis.libelle).foregroundStyle(couleur(ligne.avis))
                        if ligne.depasse && ligne.avis != .depasse {
                            Text("Plus que le reste dû").foregroundStyle(.red)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(Montant.texte(ligne.operation.montant)).monospacedDigit()
                Picker("Facture", selection: Binding(
                    get: { ligne.facture },
                    set: { ligne.facture = $0; ligne.retenue = ligne.estPointable }
                )) {
                    Text("Aucune facture").tag(Facture?.none)
                    ForEach(aEncaisser) { f in
                        Text("\(f.numero ?? "") · \(f.nomClient) · \(Montant.texte(f.resteDu))").tag(Facture?.some(f))
                    }
                }
                .labelsHidden()
                .frame(width: 260)
                Picker("Mode", selection: $ligne.mode) {
                    Text(ModePaiement.virement.libelle).tag(ModePaiement.virement)
                    Text(ModePaiement.wero.libelle).tag(ModePaiement.wero)
                }
                .labelsHidden()
                .frame(width: 100)
                .disabled(!ligne.estPointable)
            }
            .padding(.vertical, 2)
        }
    }

    private func couleur(_ avis: Rapprochement.Avis) -> Color {
        switch avis {
        case .sur: .green
        case .aVerifier: .orange
        case .depasse: .red
        case .dejaPointe, .versementStripe, .inconnu: .secondary
        }
    }

    // MARK: Validation

    private func pointer() {
        let choix = retenues.compactMap { l in
            l.facture.map { Rapprochement.Choix(operation: l.operation, facture: $0, mode: l.mode) }
        }
        bilan = Rapprochement.pointer(choix, contexte: contexte)
        let contexte = contexte
        let (stripe, superpdp) = (stripe, superpdp)
        Task {
            // Un lien de carte ne doit plus demander une somme déjà virée ; la plateforme reçoit l'encaissement.
            await stripe?.synchroniser(contexte: contexte)
            await superpdp?.synchroniser(contexte: contexte)
        }
    }

    private func resultat(_ bilan: Rapprochement.Bilan) -> some View {
        let n = bilan.encaissements.count
        let total = bilan.encaissements.reduce(Decimal(0)) { $0 + $1.montant }
        return VStack(alignment: .leading, spacing: 12) {
            Label("\(n) encaissement\(n > 1 ? "s" : "") pointé\(n > 1 ? "s" : ""), \(Montant.texte(total)) au total.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.title3)
            ForEach(bilan.encaissements) { LignePaiement(paiement: $0) }
            if !bilan.erreurs.isEmpty {
                Text("Non enregistrés :").font(.headline)
                ForEach(bilan.erreurs, id: \.self) { Text($0).foregroundStyle(.red) }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

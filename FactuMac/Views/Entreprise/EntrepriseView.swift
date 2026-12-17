import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Réglages de l'entreprise : identité, coordonnées, banque et mentions légales.
struct EntrepriseView: View {
    @Environment(\.modelContext) private var contexte
    @Query private var entreprises: [Entreprise]

    var body: some View {
        Group {
            if let entreprise = entreprises.first {
                EntrepriseFormulaire(entreprise: entreprise)
            } else {
                ProgressView()
                    .onAppear { contexte.insert(Entreprise()) }
            }
        }
        .navigationTitle("Mon entreprise")
    }
}

private struct EntrepriseFormulaire: View {
    @Bindable var entreprise: Entreprise
    @Environment(\.rechercheEntreprises) private var service

    @State private var chargement = false
    @State private var message: String?
    @State private var choixLogo = false
    @State private var erreurLogo: String?

    var body: some View {
        Form {
            Section("Identité") {
                TextField("Prénom et nom", text: $entreprise.nom)
                if !entreprise.denominationLegale.isEmpty {
                    LabeledContent("Sur vos documents", value: entreprise.denominationLegale)
                }
                TextField("Nom commercial (facultatif)", text: $entreprise.nomCommercial)
                LabeledContent("SIRET") {
                    HStack {
                        TextField("SIRET", text: $entreprise.siret, prompt: Text("14 chiffres"))
                            .labelsHidden()
                            .monospacedDigit()
                        if chargement { ProgressView().controlSize(.small) }
                        Button("Compléter") { Task { await completer() } }
                            .disabled(!IdentifiantsEntreprise.estSIRETValide(entreprise.siret) || chargement)
                            .help("Remplit l'adresse et le code APE depuis l'annuaire des entreprises")
                    }
                }
                if !entreprise.siret.isEmpty && !IdentifiantsEntreprise.estSIRETValide(entreprise.siret) {
                    Text("Ce SIRET n'est pas valide.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                TextField("Code APE", text: $entreprise.codeAPE)
                LabeledContent("Régime", value: Entreprise.regimeFiscal)
                Picker("Déclaration URSSAF", selection: $entreprise.periodiciteURSSAF) {
                    ForEach(PeriodiciteURSSAF.allCases) { Text($0.libelle).tag($0) }
                }
            }

            Section("Coordonnées") {
                TextField("Adresse", text: $entreprise.adresse)
                TextField("Complément", text: $entreprise.complementAdresse)
                TextField("Code postal", text: $entreprise.codePostal)
                TextField("Ville", text: $entreprise.ville)
                TextField("E-mail", text: $entreprise.email)
                TextField("Téléphone", text: $entreprise.telephone)
                TextField("Site web", text: $entreprise.siteWeb)
            }

            Section {
                TextField("IBAN", text: $entreprise.iban)
                    .monospaced()
                TextField("BIC", text: $entreprise.bic)
                    .monospaced()
            } header: {
                Text("Banque")
            } footer: {
                Text("Affichés sur les factures pour le paiement par virement.")
            }

            Section {
                TextField("Mention TVA", text: $entreprise.mentionTVA)
                Stepper(value: $entreprise.delaiPaiementJours, in: 0...60, step: 5) {
                    LabeledContent("Délai de paiement", value: entreprise.delaiPaiementJours == 0
                        ? "À réception"
                        : "\(entreprise.delaiPaiementJours) jours")
                }
                TextField("Pénalités de retard", text: $entreprise.mentionPenalites, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Mentions sur les factures")
            } footer: {
                Text("Entre professionnels, le délai de paiement ne peut pas dépasser 60 jours.")
            }

            Section("Devis") {
                Stepper(value: $entreprise.validiteDevisJours, in: 15...180, step: 15) {
                    LabeledContent("Validité des devis", value: "\(entreprise.validiteDevisJours) jours")
                }
                Stepper(value: $entreprise.pourcentageAcompteDefaut, in: 0...100, step: 5) {
                    LabeledContent("Acompte proposé", value: entreprise.pourcentageAcompteDefaut == 0
                        ? "Aucun" : "\(entreprise.pourcentageAcompteDefaut) %")
                }
            }

            Section {
                LabeledContent("Logo") {
                    HStack(spacing: 12) {
                        if let donnees = entreprise.logo, let image = NSImage(data: donnees) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 112, maxHeight: 56)
                                .padding(4)
                                .background(.white, in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                                .help(LogoEntreprise.dimensions(donnees).map { "\(Int($0.width)) × \(Int($0.height)) pixels" } ?? "")
                        }
                        Button(entreprise.logo == nil ? "Choisir une image…" : "Remplacer…") { choixLogo = true }
                        if entreprise.logo != nil {
                            Button("Retirer", role: .destructive) { entreprise.logo = nil }
                        }
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first, let donnees = try? Data(contentsOf: url) else { return false }
                    importerLogo(donnees)
                    return true
                }
                LabeledContent("Couleur des titres et filets") {
                    HStack {
                        ColorPicker("Couleur des titres et filets", selection: couleurDocuments, supportsOpacity: false)
                            .labelsHidden()
                        Button("Noir et gris") { entreprise.couleurDocuments = "" }
                            .disabled(entreprise.couleurDocuments.isEmpty)
                    }
                }
            } header: {
                Text("Apparence des documents")
            } footer: {
                Text("Logo carré (500 × 500 pixels) ou long (1000 × 500), en PNG ou JPEG ; il s'affiche en haut à gauche des devis, factures, acomptes et avoirs. La couleur et le logo s'appliquent aux aperçus et aux documents émis ensuite ; les PDF déjà émis restent inchangés.")
            }

            if let message {
                Section {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choixLogo, allowedContentTypes: [.image]) { resultat in
            guard case .success(let url) = resultat else { return }
            let acces = url.startAccessingSecurityScopedResource()
            defer { if acces { url.stopAccessingSecurityScopedResource() } }
            do {
                importerLogo(try Data(contentsOf: url))
            } catch {
                erreurLogo = error.localizedDescription
            }
        }
        .alert("Logo non importé", isPresented: Binding(get: { erreurLogo != nil }, set: { if !$0 { erreurLogo = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreurLogo ?? "")
        }
    }

    private func importerLogo(_ donnees: Data) {
        do {
            entreprise.logo = try LogoEntreprise.preparer(donnees)
        } catch {
            erreurLogo = error.localizedDescription
        }
    }

    /// Lien entre le panneau de couleurs de macOS et la couleur enregistrée (texte hexadécimal).
    private var couleurDocuments: Binding<Color> {
        Binding(
            get: { Color(hex: entreprise.couleurDocuments) ?? .black },
            set: { entreprise.couleurDocuments = $0.hex }
        )
    }

    private func completer() async {
        chargement = true
        message = nil
        defer { chargement = false }
        do {
            guard let trouvee = try await service.rechercher(entreprise.siret).first else {
                message = "Aucune entreprise trouvée pour ce SIRET."
                return
            }
            if entreprise.nom.isEmpty { entreprise.nom = trouvee.nom.capitalized }
            entreprise.siret = trouvee.siret
            entreprise.adresse = trouvee.adresse
            entreprise.codePostal = trouvee.codePostal
            entreprise.ville = trouvee.ville
            entreprise.codeAPE = trouvee.codeNAF
            message = "Coordonnées complétées depuis l'annuaire des entreprises."
        } catch {
            message = error.localizedDescription
        }
    }
}

#Preview {
    EntrepriseView()
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

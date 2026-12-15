import SwiftUI
import SwiftData

struct ClientFormView: View {
    let client: Client?
    /// Appelé avec le client enregistré (création depuis un devis ou une facture, par exemple).
    var surEnregistrement: ((Client) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var contexte
    @Environment(\.rechercheEntreprises) private var service

    @State private var brouillon: ClientBrouillon
    @State private var recherchePresentee = false
    @State private var chargement = false
    @State private var erreur: String?

    init(client: Client?, surEnregistrement: ((Client) -> Void)? = nil) {
        self.client = client
        self.surEnregistrement = surEnregistrement
        _brouillon = State(initialValue: client.map { ClientBrouillon(client: $0) } ?? ClientBrouillon())
    }

    private var siretInvalide: Bool {
        !brouillon.siret.isEmpty && !IdentifiantsEntreprise.estSIRETValide(brouillon.siret)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Type de client", selection: $brouillon.type) {
                        ForEach(TypeClient.allCases) { type in
                            Text(type.libelle).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(client == nil ? "Nouveau client" : "Modifier le client")
                        .font(.title3.bold())
                }

                if brouillon.type == .professionnel {
                    Section("Identification") {
                        LabeledContent("SIRET") {
                            HStack {
                                TextField("SIRET", text: $brouillon.siret, prompt: Text("14 chiffres"))
                                    .labelsHidden()
                                    .monospacedDigit()
                                if chargement {
                                    ProgressView().controlSize(.small)
                                }
                                Button("Compléter") {
                                    Task { await completerDepuisSIRET() }
                                }
                                .disabled(!IdentifiantsEntreprise.estSIRETValide(brouillon.siret) || chargement)
                                .help("Remplit la raison sociale et l'adresse depuis l'annuaire des entreprises")
                            }
                        }
                        if siretInvalide {
                            Text("Ce SIRET n'est pas valide : il faut 14 chiffres et une clé de contrôle correcte.")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        TextField("Raison sociale", text: $brouillon.raisonSociale)
                        TextField("N° TVA intracommunautaire", text: $brouillon.tvaIntracom)
                        TextField("Code NAF", text: $brouillon.codeNAF)
                        Button("Rechercher une entreprise par nom…") {
                            recherchePresentee = true
                        }
                    }
                }

                Section("Contact") {
                    TextField(brouillon.type == .professionnel ? "Nom du contact" : "Nom et prénom", text: $brouillon.nomContact)
                    TextField("E-mail", text: $brouillon.email)
                    TextField("Téléphone", text: $brouillon.telephone)
                }

                Section("Adresse") {
                    TextField("Adresse", text: $brouillon.adresse)
                    TextField("Complément", text: $brouillon.complementAdresse)
                    TextField("Code postal", text: $brouillon.codePostal)
                    TextField("Ville", text: $brouillon.ville)
                    TextField("Pays", text: $brouillon.pays)
                }

                Section("Notes") {
                    TextField("Notes", text: $brouillon.notes, axis: .vertical)
                        .lineLimit(3...6)
                        .labelsHidden()
                }

                if let erreur {
                    Section {
                        Label(erreur, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Enregistrer") { enregistrer() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!brouillon.estValide)
            }
            .padding()
        }
        .frame(minWidth: 500, idealWidth: 540, minHeight: 600, idealHeight: 680)
        .sheet(isPresented: $recherchePresentee) {
            RechercheEntrepriseView { trouvee in
                brouillon.remplir(avec: trouvee)
            }
        }
    }

    private func completerDepuisSIRET() async {
        chargement = true
        erreur = nil
        defer { chargement = false }
        do {
            let resultats = try await service.rechercher(brouillon.siret)
            guard let trouvee = resultats.first else {
                erreur = "Aucune entreprise trouvée pour ce SIRET."
                return
            }
            brouillon.remplir(avec: trouvee)
            if !trouvee.estActive {
                erreur = "Attention : cet établissement est indiqué comme fermé."
            }
        } catch {
            erreur = error.localizedDescription
        }
    }

    private func enregistrer() {
        if let client {
            brouillon.appliquer(a: client)
            surEnregistrement?(client)
        } else {
            let nouveau = Client()
            brouillon.appliquer(a: nouveau)
            contexte.insert(nouveau)
            surEnregistrement?(nouveau)
        }
        dismiss()
    }
}

#Preview {
    ClientFormView(client: nil)
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

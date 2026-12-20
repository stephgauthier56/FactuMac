import SwiftUI
import SwiftData

struct ClientFormView: View {
    let client: Client?
    /// SIRET déjà tapé ailleurs (recherche du parcours pas à pas) : la fiche se complète dès l'ouverture.
    private let siretInitial: String
    /// Appelé avec le client enregistré (création depuis un devis ou une facture, par exemple).
    var surEnregistrement: ((Client) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var contexte
    @Environment(\.rechercheEntreprises) private var service
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?

    @State private var brouillon: ClientBrouillon
    @State private var recherchePresentee = false
    @State private var chargement = false
    @State private var erreur: String?

    init(client: Client?, siretInitial: String = "", surEnregistrement: ((Client) -> Void)? = nil) {
        self.client = client
        self.siretInitial = siretInitial
        self.surEnregistrement = surEnregistrement
        var depart = client.map { ClientBrouillon(client: $0) } ?? ClientBrouillon()
        if client == nil { depart.siret = siretInitial }
        _brouillon = State(initialValue: depart)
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
                        if let erreur {
                            Label(erreur, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                        TextField("Raison sociale", text: $brouillon.raisonSociale)
                        TextField("N° TVA intracommunautaire", text: $brouillon.tvaIntracom)
                        TextField("Code NAF", text: $brouillon.codeNAF)
                        LabeledContent("Adresse de facturation électronique") {
                            HStack {
                                TextField("Adresse", text: $brouillon.adresseFacturation, prompt: Text("SIREN par défaut"))
                                    .labelsHidden()
                                    .monospaced()
                                if let superpdp, superpdp.estConfigure {
                                    Button("Annuaire") { Task { await chercherAdresse(superpdp) } }
                                        .disabled(!IdentifiantsEntreprise.estSIRETValide(brouillon.siret) || chargement)
                                        .help("Cherche l'adresse du client dans l'annuaire des plateformes agréées")
                                }
                            }
                        }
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
        .task {
            if client == nil, !siretInitial.isEmpty { await completerDepuisSIRET() }
        }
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

    private func chercherAdresse(_ superpdp: EtatSuperPDP) async {
        chargement = true
        erreur = nil
        defer { chargement = false }
        do {
            if let adresse = try await superpdp.chercherAdresse(siret: brouillon.siret) {
                brouillon.adresseFacturation = adresse
            } else {
                erreur = "Ce client n'est pas encore inscrit dans l'annuaire : le SIREN servira d'adresse."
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

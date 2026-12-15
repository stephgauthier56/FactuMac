import SwiftUI
import SwiftData

struct ClientsView: View {
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Query(sort: \Client.raisonSociale) private var clients: [Client]

    @State private var selection: Set<Client.ID> = []
    @State private var recherche = ""
    @State private var edition: EditionClient?
    @State private var aSupprimer: [Client] = []
    @State private var fiche: Client?

    /// Ouverture du formulaire : `client` vaut nil pour une création.
    struct EditionClient: Identifiable {
        let id = UUID()
        let client: Client?
    }

    private var clientsFiltres: [Client] {
        let termes = recherche.trimmingCharacters(in: .whitespaces)
        let tries = clients.sorted { $0.nomAffiche.localizedStandardCompare($1.nomAffiche) == .orderedAscending }
        guard !termes.isEmpty else { return tries }
        let chiffres = IdentifiantsEntreprise.chiffres(termes)
        return tries.filter { client in
            client.nomAffiche.localizedCaseInsensitiveContains(termes)
                || client.nomContact.localizedCaseInsensitiveContains(termes)
                || client.ville.localizedCaseInsensitiveContains(termes)
                || client.email.localizedCaseInsensitiveContains(termes)
                || (!chiffres.isEmpty && client.siret.contains(chiffres))
        }
    }

    var body: some View {
        NavigationStack {
            liste
                .navigationDestination(item: $fiche) { ClientDetailView(client: $0) }
        }
    }

    private var liste: some View {
        Table(clientsFiltres, selection: $selection) {
            TableColumn("Nom") { client in
                VStack(alignment: .leading, spacing: 2) {
                    Text(client.nomAffiche)
                    if !client.raisonSociale.isEmpty && !client.nomContact.isEmpty {
                        Text(client.nomContact)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            TableColumn("Type") { client in
                Text(client.type.libelle)
            }
            .width(ideal: 90)
            TableColumn("Ville") { client in
                Text(client.ville)
            }
            TableColumn("SIRET") { client in
                Text(IdentifiantsEntreprise.formaterSIRET(client.siret))
                    .monospacedDigit()
            }
            TableColumn("E-mail") { client in
                Text(client.email)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BarreResume(texte: clientsFiltres.count > 1 ? "\(clientsFiltres.count) clients" : "\(clientsFiltres.count) client")
        }
        .contextMenu(forSelectionType: Client.ID.self) { ids in
            if ids.count == 1, let client = clients.first(where: { $0.id == ids.first }) {
                Button("Ouvrir la fiche") { fiche = client }
                Button("Modifier…") { edition = EditionClient(client: client) }
                Divider()
                Button("Nouveau devis") { navigation.ouvrir(Creation.devis(pour: client, contexte: contexte)) }
                Button("Nouvelle facture") { navigation.ouvrir(Creation.facture(pour: client, contexte: contexte)) }
                Divider()
            }
            if !ids.isEmpty {
                let choisis = clients.filter { ids.contains($0.id) }
                Button("Supprimer…", role: .destructive) {
                    aSupprimer = choisis
                }
                .disabled(choisis.contains { $0.aDesDocuments })
                .help("Un client qui a des devis ou des factures ne peut pas être supprimé")
            }
        } primaryAction: { ids in
            ouvrir(ids)
        }
        .overlay {
            if clients.isEmpty {
                ContentUnavailableView {
                    Label("Aucun client", systemImage: "person.2")
                } description: {
                    Text("Ajoutez votre premier client. Son SIRET suffit pour retrouver ses coordonnées.")
                } actions: {
                    Button("Nouveau client") { edition = EditionClient(client: nil) }
                }
            } else if clientsFiltres.isEmpty {
                ContentUnavailableView.search(text: recherche)
            }
        }
        .searchable(text: $recherche, prompt: "Nom, ville, SIRET…")
        .navigationTitle("Clients")
        .toolbar {
            ToolbarItem {
                Button {
                    edition = EditionClient(client: nil)
                } label: {
                    Label("Nouveau client", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(item: $edition) { edition in
            ClientFormView(client: edition.client)
        }
        .confirmationDialog(
            aSupprimer.count > 1 ? "Supprimer ces \(aSupprimer.count) clients ?" : "Supprimer ce client ?",
            isPresented: Binding(
                get: { !aSupprimer.isEmpty },
                set: { if !$0 { aSupprimer = [] } }
            ),
            titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) {
                for client in aSupprimer { contexte.delete(client) }
                selection.removeAll()
                aSupprimer = []
            }
        } message: {
            Text("Cette action est définitive.")
        }
    }

    private func ouvrir(_ ids: Set<Client.ID>) {
        guard ids.count == 1, let id = ids.first, let client = clients.first(where: { $0.id == id }) else { return }
        fiche = client
    }
}

#Preview {
    ClientsView()
        .environment(Navigation())
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

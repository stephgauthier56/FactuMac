import SwiftUI
import SwiftData

/// Choix du client d'un document, avec création d'un nouveau client sans quitter le document.
struct ChoixClient: View {
    @Binding var client: Client?
    var desactive = false

    @Query(sort: \Client.raisonSociale) private var clients: [Client]
    @State private var creation = false

    var body: some View {
        LabeledContent("Client") {
            HStack {
                Picker("Client", selection: $client) {
                    Text("Choisir…").tag(Client?.none)
                    ForEach(clients.sorted { $0.nomAffiche.localizedStandardCompare($1.nomAffiche) == .orderedAscending }) {
                        Text($0.nomAffiche).tag(Client?.some($0))
                    }
                }
                .labelsHidden()
                Button {
                    creation = true
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .buttonStyle(.borderless)
                .help("Nouveau client…")
            }
            .disabled(desactive)
        }
        .sheet(isPresented: $creation) {
            ClientFormView(client: nil) { client = $0 }
        }
    }
}

import SwiftUI

enum Rubrique: String, CaseIterable, Identifiable, Hashable {
    case clients, devis, factures, paiements, livreRecettes, urssaf, entreprise

    var id: Self { self }

    var titre: String {
        switch self {
        case .clients: "Clients"
        case .devis: "Devis"
        case .factures: "Factures"
        case .paiements: "Paiements"
        case .livreRecettes: "Livre de recettes"
        case .urssaf: "Déclaration URSSAF"
        case .entreprise: "Mon entreprise"
        }
    }

    var symbole: String {
        switch self {
        case .clients: "person.2"
        case .devis: "doc.text"
        case .factures: "doc.richtext"
        case .paiements: "eurosign.circle"
        case .livreRecettes: "book.closed"
        case .urssaf: "building.columns"
        case .entreprise: "briefcase"
        }
    }

    var estDisponible: Bool { self == .clients || self == .entreprise }
}

struct ContentView: View {
    @State private var rubrique: Rubrique? = .clients

    var body: some View {
        NavigationSplitView {
            List(selection: $rubrique) {
                Section("Ventes") {
                    ForEach([Rubrique.clients, .devis, .factures]) { ligne($0) }
                }
                Section("Suivi") {
                    ForEach([Rubrique.paiements, .livreRecettes, .urssaf]) { ligne($0) }
                }
                Section("Réglages") {
                    ligne(.entreprise)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            switch rubrique {
            case .clients?:
                ClientsView()
            case .entreprise?:
                EntrepriseView()
            case let autre?:
                ContentUnavailableView(
                    autre.titre,
                    systemImage: autre.symbole,
                    description: Text("Cette rubrique arrive dans une prochaine étape.")
                )
            case nil:
                ContentUnavailableView("Choisissez une rubrique", systemImage: "sidebar.left")
            }
        }
    }

    private func ligne(_ r: Rubrique) -> some View {
        Label(r.titre, systemImage: r.symbole)
            .foregroundStyle(r.estDisponible ? Color.primary : Color.secondary)
            .tag(r)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Entreprise.self, Client.self], inMemory: true)
}

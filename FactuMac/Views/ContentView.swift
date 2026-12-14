import SwiftUI

enum Rubrique: String, CaseIterable, Identifiable, Hashable {
    case clients, catalogue, devis, factures, paiements, livreRecettes, urssaf, entreprise

    var id: Self { self }

    var titre: String {
        switch self {
        case .clients: "Clients"
        case .catalogue: "Catalogue"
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
        case .catalogue: "shippingbox"
        case .devis: "doc.text"
        case .factures: "doc.richtext"
        case .paiements: "eurosign.circle"
        case .livreRecettes: "book.closed"
        case .urssaf: "building.columns"
        case .entreprise: "briefcase"
        }
    }

    var estDisponible: Bool { true }
}

/// État de navigation partagé, pour ouvrir une facture depuis un devis par exemple.
@Observable
final class Navigation {
    var rubrique: Rubrique? = .clients
    var devisOuvert: Devis?
    var factureOuverte: Facture?

    func ouvrir(_ facture: Facture) {
        rubrique = .factures
        factureOuverte = facture
    }

    func ouvrir(_ devis: Devis) {
        rubrique = .devis
        devisOuvert = devis
    }
}

struct ContentView: View {
    @State private var navigation = Navigation()
    @Environment(GestionBases.self) private var bases

    /// Couleur des libellés choisie pour la base ouverte, sinon couleurs du système.
    private var couleurLibelles: Color? { Color(hex: bases.courante.couleur) }

    var body: some View {
        NavigationSplitView {
            List(selection: $navigation.rubrique) {
                Section("Ventes") {
                    ForEach([Rubrique.clients, .catalogue, .devis, .factures]) { ligne($0) }
                }
                Section("Suivi") {
                    ForEach([Rubrique.paiements, .livreRecettes, .urssaf]) { ligne($0) }
                }
                Section("Réglages") {
                    ligne(.entreprise)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    SelecteurBase()
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            detail
        }
        .environment(navigation)
    }

    @ViewBuilder private var detail: some View {
        Group {
            switch navigation.rubrique {
            case .clients?:
                ClientsView()
            case .catalogue?:
                CatalogueView()
            case .devis?:
                DevisListeView()
            case .factures?:
                FacturesListeView()
            case .paiements?:
                PaiementsView()
            case .livreRecettes?:
                LivreRecettesView()
            case .urssaf?:
                URSSAFView()
            case .entreprise?:
                EntrepriseView()
            case nil:
                ContentUnavailableView("Choisissez une rubrique", systemImage: "sidebar.left")
            }
        }
    }

    private func ligne(_ r: Rubrique) -> some View {
        Label {
            Text(r.titre)
        } icon: {
            Image(systemName: r.symbole)
                .foregroundStyle(couleurLibelles.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
        }
        .foregroundStyle(r.estDisponible ? (couleurLibelles ?? .primary) : Color.secondary)
        .tag(r)
    }
}

#Preview {
    ContentView()
        .environment(try! GestionBases(dossier: .temporaryDirectory.appending(path: "apercu")))
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

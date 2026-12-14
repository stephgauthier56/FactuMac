import SwiftUI

/// Recherche dans l'annuaire public des entreprises (SIRET, SIREN ou nom).
struct RechercheEntrepriseView: View {
    var choisir: (EntrepriseTrouvee) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.rechercheEntreprises) private var service

    @State private var requete = ""
    @State private var resultats: [EntrepriseTrouvee] = []
    @State private var selection: EntrepriseTrouvee.ID?
    @State private var etat: Etat = .initial

    enum Etat: Equatable {
        case initial, chargement, termine
        case erreur(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Recherche", text: $requete, prompt: Text("SIRET, SIREN ou nom de l'entreprise"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .onSubmit { lancer() }
                Button("Rechercher") { lancer() }
                    .disabled(requete.trimmingCharacters(in: .whitespaces).isEmpty || etat == .chargement)
            }
            .padding()

            List(resultats, selection: $selection) { entreprise in
                LigneEntreprise(entreprise: entreprise)
                    .tag(entreprise.id)
            }
            .contextMenu(forSelectionType: EntrepriseTrouvee.ID.self) { _ in
            } primaryAction: { ids in
                if let id = ids.first { valider(id) }
            }
            .overlay { messageEtat }

            Divider()
            HStack {
                Text("Source : annuaire des entreprises (INSEE), recherche-entreprises.api.gouv.fr")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Choisir") {
                    if let selection { valider(selection) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
            .padding()
        }
        .frame(minWidth: 560, idealWidth: 620, minHeight: 440, idealHeight: 520)
    }

    @ViewBuilder
    private var messageEtat: some View {
        switch etat {
        case .initial:
            ContentUnavailableView(
                "Annuaire des entreprises",
                systemImage: "building.2",
                description: Text("Saisissez un SIRET pour retrouver un établissement précis, ou un nom pour chercher.")
            )
        case .chargement:
            ProgressView()
        case .termine where resultats.isEmpty:
            ContentUnavailableView("Aucun résultat", systemImage: "magnifyingglass")
        case .termine:
            EmptyView()
        case .erreur(let message):
            ContentUnavailableView(
                "Recherche impossible",
                systemImage: "wifi.exclamationmark",
                description: Text(message)
            )
        }
    }

    private func lancer() {
        let texte = requete
        etat = .chargement
        selection = nil
        Task {
            do {
                resultats = try await service.rechercher(texte)
                selection = resultats.count == 1 ? resultats.first?.id : nil
                etat = .termine
            } catch {
                resultats = []
                etat = .erreur(error.localizedDescription)
            }
        }
    }

    private func valider(_ id: EntrepriseTrouvee.ID) {
        guard let entreprise = resultats.first(where: { $0.id == id }) else { return }
        choisir(entreprise)
        dismiss()
    }
}

private struct LigneEntreprise: View {
    let entreprise: EntrepriseTrouvee

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entreprise.nom).bold()
                if entreprise.estSiege { Badge(texte: "Siège", couleur: .blue) }
                if !entreprise.estActive { Badge(texte: "Fermé", couleur: .red) }
            }
            Text("SIRET \(IdentifiantsEntreprise.formaterSIRET(entreprise.siret))")
                .font(.caption)
                .monospacedDigit()
            Text([entreprise.adresse, "\(entreprise.codePostal) \(entreprise.ville)"]
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct Badge: View {
    let texte: String
    let couleur: Color

    var body: some View {
        Text(texte)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(couleur.opacity(0.15), in: Capsule())
            .foregroundStyle(couleur)
    }
}

#Preview {
    RechercheEntrepriseView { _ in }
}

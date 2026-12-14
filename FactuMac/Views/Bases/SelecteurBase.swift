import SwiftUI

/// Sélecteur de base, en bas de la barre latérale.
struct SelecteurBase: View {
    @Environment(GestionBases.self) private var bases
    @State private var erreur: String?

    private var gestion: Binding<Bool> {
        Binding(get: { bases.demandeGestion }, set: { bases.demandeGestion = $0 })
    }
    private var nouvelle: Binding<Bool> {
        Binding(get: { bases.demandeNouvelle }, set: { bases.demandeNouvelle = $0 })
    }

    var body: some View {
        Menu {
            Section("Ouvrir une base") {
                ForEach(bases.bases) { base in
                    Button {
                        ouvrir(base)
                    } label: {
                        if base.id == bases.courante.id {
                            Label(base.nom, systemImage: "checkmark")
                        } else {
                            Text(base.nom)
                        }
                    }
                }
            }
            Divider()
            Button("Nouvelle base…") { bases.demandeNouvelle = true }
            Button("Nouvelle base de démonstration") { faire { try bases.creerEtOuvrirDemo() } }
            Divider()
            Button("Gérer les bases…") { bases.demandeGestion = true }
        } label: {
            Label(bases.courante.nom,
                  systemImage: bases.courante.estDemo ? "testtube.2" : "cylinder.split.1x2")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .safeAreaInset(edge: .top, spacing: 2) {
            Text("BASE DE DONNÉES")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 8)
        }
        .tint(Color(hex: bases.courante.couleur) ?? (bases.courante.estDemo ? .orange : nil))
        .help("Changer de base de données")
        .sheet(isPresented: gestion) { GestionBasesView() }
        .sheet(isPresented: nouvelle) {
            SaisieNomBase(titre: "Nouvelle base", valider: "Créer et ouvrir") { nom in
                try bases.ouvrir(try bases.creer(nom: nom))
            }
        }
        .alert("Base de données", isPresented: Binding(get: { erreur != nil || bases.derniereErreur != nil },
                                                        set: { if !$0 { erreur = nil; bases.derniereErreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur ?? bases.derniereErreur ?? "")
        }
    }

    private func ouvrir(_ base: BaseDonnees) {
        faire { try bases.ouvrir(base) }
    }

    private func faire(_ action: () throws -> Void) {
        do { try action() } catch { erreur = error.localizedDescription }
    }
}

/// Liste des bases : renommer, supprimer, voir l'emplacement.
struct GestionBasesView: View {
    @Environment(GestionBases.self) private var bases
    @Environment(\.dismiss) private var fermer
    @State private var aRenommer: BaseDonnees?
    @State private var aSupprimer: BaseDonnees?
    @State private var erreur: String?

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(bases.bases) { base in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(base.nom).fontWeight(base.id == bases.courante.id ? .semibold : .regular)
                                if base.id == bases.courante.id { Text("ouverte").font(.caption).foregroundStyle(.secondary) }
                                if base.estDemo { Text("démo").font(.caption).foregroundStyle(.orange) }
                            }
                            Text("Créée le \(base.dateCreation.formatted(date: .long, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        ColorPicker("Couleur des libellés", selection: couleur(de: base), supportsOpacity: false)
                            .labelsHidden()
                            .help("Couleur des libellés de la barre latérale pour cette base")
                        Button {
                            changerCouleur(base, nil)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .disabled(base.couleur == nil)
                        .help("Revenir aux couleurs du système")
                        Button("Ouvrir") {
                            do { try bases.ouvrir(base); fermer() } catch { erreur = error.localizedDescription }
                        }
                        .disabled(base.id == bases.courante.id)
                        Button("Renommer…") { aRenommer = base }
                        Button("Afficher dans le Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([bases.emplacement(base)])
                        }
                        Button(role: .destructive) { aSupprimer = base } label: { Image(systemName: "trash") }
                            .disabled(base.id == bases.courante.id)
                            .help(base.id == bases.courante.id ? "Ouvrez une autre base pour supprimer celle-ci" : "Supprimer")
                    }
                    .padding(.vertical, 4)
                }
            }
            Divider()
            HStack {
                Text("Chaque base a ses propres clients, catalogue, devis, factures et paiements.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Terminé") { fermer() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 800, height: 360)
        .sheet(item: $aRenommer) { base in
            SaisieNomBase(titre: "Renommer « \(base.nom) »", valider: "Renommer", initial: base.nom) { nom in
                try bases.renommer(base, en: nom)
            }
        }
        .confirmationDialog("Supprimer la base « \(aSupprimer?.nom ?? "") » ?", isPresented: Binding(
            get: { aSupprimer != nil }, set: { if !$0 { aSupprimer = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer définitivement", role: .destructive) {
                if let b = aSupprimer {
                    do { try bases.supprimer(b) } catch { erreur = error.localizedDescription }
                }
                aSupprimer = nil
            }
        } message: {
            Text("Tous ses clients, devis, factures, paiements et PDF archivés seront effacés. Cette action est irréversible.")
        }
        .alert("Base de données", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur ?? "")
        }
    }

    /// Lien entre le panneau de couleurs de macOS et la couleur enregistrée de la base.
    private func couleur(de base: BaseDonnees) -> Binding<Color> {
        Binding(
            get: { Color(hex: bases.bases.first { $0.id == base.id }?.couleur) ?? .accentColor },
            set: { changerCouleur(base, $0.hex) }
        )
    }

    private func changerCouleur(_ base: BaseDonnees, _ hex: String?) {
        do { try bases.changerCouleur(base, en: hex) } catch { erreur = error.localizedDescription }
    }
}

private struct SaisieNomBase: View {
    let titre: String
    let valider: String
    var initial = ""
    let action: (String) throws -> Void

    @Environment(\.dismiss) private var fermer
    @State private var nom = ""
    @State private var erreur: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(titre).font(.headline)
            TextField("Nom de la base", text: $nom)
                .textFieldStyle(.roundedBorder)
                .onSubmit(enregistrer)
            if let erreur { Text(erreur).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                Button(valider, action: enregistrer).keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 380)
        .onAppear { nom = initial }
    }

    private func enregistrer() {
        do {
            try action(nom)
            fermer()
        } catch {
            erreur = error.localizedDescription
        }
    }
}

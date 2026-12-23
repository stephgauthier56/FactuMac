import SwiftUI
import SwiftData

@main
struct FactuMacApp: App {
    /// Lancé avec `-verifier-lancement` (par scripts/publier.sh), l'app quitte aussitôt avec le code 0,
    /// sans ouvrir aucune base : cela prouve que ses frameworks se chargent.
    /// Lancé avec l'argument `-demo`, l'app ouvre la base « Démo » (créée au besoin).
    @State private var bases: GestionBases
    @State private var sauvegardes: Sauvegardes
    @State private var maj = MiseAJour()

    init() {
        if CommandLine.arguments.contains("-verifier-lancement") { exit(0) }
        let b: GestionBases
        do {
            b = try GestionBases(ouvrirDemo: CommandLine.arguments.contains("-demo"))
        } catch {
            Self.quitterSansBase(error)
        }
        _bases = State(initialValue: b)
        _sauvegardes = State(initialValue: Sauvegardes(bases: b))
    }

    /// Aucune base ne s'ouvre : l'explique et quitte, plutôt que de planter à chaque lancement.
    private static func quitterSansBase(_ erreur: Error) -> Never {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        let alerte = NSAlert()
        alerte.alertStyle = .critical
        alerte.messageText = "FactuMac ne peut pas s'ouvrir"
        alerte.informativeText = erreur.localizedDescription
        alerte.addButton(withTitle: "Quitter")
        if case GestionBases.Erreur.ouvertureImpossible(_, let fichier, _) = erreur {
            alerte.addButton(withTitle: "Afficher le fichier dans le Finder")
            if alerte.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([fichier]) }
        } else {
            alerte.runModal()
        }
        exit(1)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .id(bases.courante.id)
                .frame(minWidth: 900, minHeight: 560)
                .modelContainer(bases.conteneur)
                .environment(bases)
                .environment(sauvegardes)
                .task { sauvegardes.demarrer() }
        }
        .commands {
            CommandesNavigation()
            CommandGroup(after: .appInfo) {
                Button("Rechercher les mises à jour…") { maj.verifierMaintenant() }
                    .disabled(!maj.peutVerifier)
            }
            CommandMenu("Base") {
                ForEach(bases.bases) { base in
                    Toggle(base.nom, isOn: Binding(
                        get: { base.id == bases.courante.id },
                        set: { if $0 { executer { try bases.ouvrir(base) } } }
                    ))
                }
                Divider()
                Button("Nouvelle base…") { bases.demandeNouvelle = true }
                Button("Nouvelle base de démonstration") { executer { try bases.creerEtOuvrirDemo() } }
                Divider()
                Button("Gérer les bases…") { bases.demandeGestion = true }
                Divider()
                Button("Sauvegarder maintenant") { bases.derniereErreur = ActionsSauvegarde.sauvegarder(sauvegardes) }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(sauvegardes.enCours)
                Button("Restaurer une sauvegarde…") {
                    bases.derniereErreur = ActionsSauvegarde.restaurer(sauvegardes, bases: bases)
                }
                Button("Choisir le dossier de sauvegarde…") { ActionsSauvegarde.choisirDossier(sauvegardes) }
            }
        }

        Settings {
            MiseAJourView()
                .environment(maj)
                .environment(bases)
                .environment(sauvegardes)
        }
    }

    private func executer(_ action: () throws -> Void) {
        do { try action() } catch { bases.derniereErreur = error.localizedDescription }
    }
}

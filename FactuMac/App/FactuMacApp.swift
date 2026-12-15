import SwiftUI
import SwiftData

@main
struct FactuMacApp: App {
    /// Lancé avec `-verifier-lancement` (par scripts/publier.sh), l'app quitte aussitôt avec le code 0,
    /// sans ouvrir aucune base : cela prouve que ses frameworks se chargent.
    /// Lancé avec l'argument `-demo`, l'app ouvre la base « Démo » (créée au besoin).
    @State private var bases: GestionBases = {
        if CommandLine.arguments.contains("-verifier-lancement") { exit(0) }
        do {
            return try GestionBases(ouvrirDemo: CommandLine.arguments.contains("-demo"))
        } catch {
            fatalError("Impossible d'ouvrir la base de données : \(error)")
        }
    }()

    @State private var maj = MiseAJour()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .id(bases.courante.id)
                .frame(minWidth: 900, minHeight: 560)
                .modelContainer(bases.conteneur)
                .environment(bases)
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
            }
        }

        Settings {
            MiseAJourView().environment(maj)
        }
    }

    private func executer(_ action: () throws -> Void) {
        do { try action() } catch { bases.derniereErreur = error.localizedDescription }
    }
}

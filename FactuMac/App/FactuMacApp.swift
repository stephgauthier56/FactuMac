import SwiftUI
import SwiftData

@main
struct FactuMacApp: App {
    /// Lancé avec l'argument `-demo`, l'app ouvre la base « Démo » (créée au besoin).
    @State private var bases: GestionBases = {
        do {
            return try GestionBases(ouvrirDemo: CommandLine.arguments.contains("-demo"))
        } catch {
            fatalError("Impossible d'ouvrir la base de données : \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .id(bases.courante.id)
                .frame(minWidth: 900, minHeight: 560)
                .modelContainer(bases.conteneur)
                .environment(bases)
        }
        .commands {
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
    }

    private func executer(_ action: () throws -> Void) {
        do { try action() } catch { bases.derniereErreur = error.localizedDescription }
    }
}

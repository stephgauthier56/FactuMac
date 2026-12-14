import Foundation
import Sparkle

/// Mise à jour automatique (Sparkle). Les pré-versions sont publiées sur le canal « beta »
/// du fichier de mises à jour ; elles ne sont proposées que si l'utilisateur les accepte.
@MainActor
@Observable
final class MiseAJour: NSObject, SPUUpdaterDelegate {
    nonisolated static let canalPreversions = "beta"
    nonisolated private static let clePreversions = "accepterPreversions"

    /// Pour l'instant, les pré-versions sont acceptées par défaut.
    var accepterPreversions: Bool {
        didSet { UserDefaults.standard.set(accepterPreversions, forKey: Self.clePreversions) }
    }
    var verificationAutomatique: Bool {
        didSet { controleur?.updater.automaticallyChecksForUpdates = verificationAutomatique }
    }
    private(set) var peutVerifier = false
    private(set) var derniereVerification: Date?

    /// Sparkle n'a de sens que si une clé publique de signature est configurée.
    static var estConfiguree: Bool {
        let cle = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !cle.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var controleur: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?

    override init() {
        UserDefaults.standard.register(defaults: [Self.clePreversions: true])
        accepterPreversions = UserDefaults.standard.bool(forKey: Self.clePreversions)
        verificationAutomatique = true
        super.init()
        // Pas de Sparkle pendant les tests ni sans clé publique.
        guard Self.estConfiguree, NSClassFromString("XCTestCase") == nil else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        controleur = c
        verificationAutomatique = c.updater.automaticallyChecksForUpdates
        derniereVerification = c.updater.lastUpdateCheckDate
        observation = c.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
            let valeur = u.canCheckForUpdates
            let date = u.lastUpdateCheckDate
            Task { @MainActor in self?.peutVerifier = valeur; self?.derniereVerification = date }
        }
    }

    func verifierMaintenant() { controleur?.checkForUpdates(nil) }

    nonisolated func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        let accepte = UserDefaults.standard.bool(forKey: Self.clePreversions)
        return Self.canaux(preversions: accepte)
    }

    nonisolated static func canaux(preversions: Bool) -> Set<String> {
        preversions ? [canalPreversions] : []
    }
}

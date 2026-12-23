import Foundation
@testable import FactuMac

/// Coffre en mémoire : les tests ne touchent pas au trousseau du Mac.
final class CoffreMemoire: CoffreCles, @unchecked Sendable {
    private var cles: [UUID: String] = [:]
    private let verrou = NSLock()
    init() {}
    func lire(base: UUID) -> String? { verrou.withLock { cles[base] } }
    func enregistrer(_ cle: String, base: UUID) throws { verrou.withLock { cles[base] = cle } }
    func supprimer(base: UUID) { verrou.withLock { cles[base] = nil } }
}

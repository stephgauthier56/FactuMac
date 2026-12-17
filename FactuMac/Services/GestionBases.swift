import Foundation
import SwiftData
import Observation

/// Une base de données FactuMac : un fichier SwiftData indépendant.
struct BaseDonnees: Codable, Identifiable, Hashable {
    var id: UUID
    var nom: String
    /// Nom du fichier dans le dossier des bases (la base principale garde « default.store »).
    var fichier: String
    var dateCreation: Date
    var estDemo: Bool = false
    /// Couleur des libellés de la barre latérale (« #RRGGBB ») ; `nil` = couleurs du système.
    var couleur: String?
}

/// Registre des bases et base ouverte. Changer de base recrée le conteneur SwiftData.
@MainActor
@Observable
final class GestionBases {
    enum Erreur: LocalizedError {
        case nomVide, nomPris(String), baseOuverte
        var errorDescription: String? {
            switch self {
            case .nomVide: "Donnez un nom à la base."
            case .nomPris(let nom): "Une base s'appelle déjà « \(nom) »."
            case .baseOuverte: "On ne peut pas supprimer la base ouverte : ouvrez-en une autre d'abord."
            }
        }
    }

    static let nomDemo = "Démo"

    private(set) var bases: [BaseDonnees] = []
    /// Demandes venues du menu Base de la barre des menus, traitées par le sélecteur.
    var demandeNouvelle = false
    var demandeGestion = false
    var derniereErreur: String?
    private(set) var courante: BaseDonnees
    private(set) var conteneur: ModelContainer

    @ObservationIgnored private let dossier: URL
    /// Conteneurs déjà ouverts, gardés en vie : pendant un changement de base, des vues de
    /// l'ancienne base peuvent encore lire leurs objets ; libérer leur conteneur ferait planter l'app.
    @ObservationIgnored private var conteneursOuverts: [UUID: ModelContainer] = [:]
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let schema = Schema(SchemaFactuMac.modeles)
    @ObservationIgnored private var registre: URL { dossier.appending(path: "FactuMac-bases.json") }

    init(dossier: URL = .applicationSupportDirectory, preferences: UserDefaults = .standard, ouvrirDemo: Bool = false) throws {
        self.dossier = dossier
        self.preferences = preferences
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)

        var liste: [BaseDonnees] = []
        if let data = try? Data(contentsOf: dossier.appending(path: "FactuMac-bases.json")),
           let lues = try? Self.decodeur.decode([BaseDonnees].self, from: data) {
            liste = lues
        }
        if liste.isEmpty {
            // Première ouverture : la base existante (ou nouvelle) devient « Principale ».
            liste = [BaseDonnees(id: UUID(), nom: "Principale", fichier: "default.store", dateCreation: Date())]
        }
        let idMemorise = preferences.string(forKey: "baseCourante").flatMap(UUID.init(uuidString:))
        let choisie = liste.first { $0.id == idMemorise } ?? liste[0]

        bases = liste
        courante = choisie
        conteneur = try Self.ouvrirConteneur(choisie, dossier: dossier, schema: schema)
        conteneursOuverts[choisie.id] = conteneur
        try enregistrerRegistre()

        if ouvrirDemo {
            try ouvrir(bases.first(where: \.estDemo) ?? creer(nom: Self.nomDemo, demo: true))
        }
    }

    private static let decodeur: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private static func ouvrirConteneur(_ base: BaseDonnees, dossier: URL, schema: Schema) throws -> ModelContainer {
        let config = ModelConfiguration(base.id.uuidString, schema: schema, url: dossier.appending(path: base.fichier))
        return try ModelContainer(for: schema, configurations: config)
    }

    private func enregistrerRegistre() throws {
        let encodeur = JSONEncoder()
        encodeur.outputFormatting = [.prettyPrinted, .sortedKeys]
        encodeur.dateEncodingStrategy = .iso8601
        try encodeur.encode(bases).write(to: registre, options: .atomic)
    }

    private func verifierNom(_ nom: String, sauf id: UUID? = nil) throws -> String {
        let n = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw Erreur.nomVide }
        if bases.contains(where: { $0.id != id && $0.nom.compare(n, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            throw Erreur.nomPris(n)
        }
        return n
    }

    /// Ouvre une base : l'interface est reconstruite sur son contenu.
    func ouvrir(_ base: BaseDonnees) throws {
        guard base.id != courante.id else { return }
        try? conteneur.mainContext.save()
        if let deja = conteneursOuverts[base.id] {
            conteneur = deja
        } else {
            conteneur = try Self.ouvrirConteneur(base, dossier: dossier, schema: schema)
            conteneursOuverts[base.id] = conteneur
        }
        courante = base
        preferences.set(base.id.uuidString, forKey: "baseCourante")
    }

    /// Crée puis ouvre une base de démonstration au nom libre (Démo, Démo 2…).
    func creerEtOuvrirDemo() throws {
        var nom = Self.nomDemo
        var n = 2
        while bases.contains(where: { $0.nom == nom }) { nom = "\(Self.nomDemo) \(n)"; n += 1 }
        try ouvrir(try creer(nom: nom, demo: true))
    }

    /// Crée une base vide, ou une base de démonstration remplie de données fictives.
    @discardableResult
    func creer(nom: String, demo: Bool = false) throws -> BaseDonnees {
        let n = try verifierNom(nom)
        let base = BaseDonnees(id: UUID(), nom: n, fichier: "Base-\(UUID().uuidString).store", dateCreation: Date(), estDemo: demo)
        if demo {
            let c = try Self.ouvrirConteneur(base, dossier: dossier, schema: schema)
            DonneesDemo.remplir(c.mainContext)
            try c.mainContext.save()
        }
        bases.append(base)
        try enregistrerRegistre()
        return base
    }

    func renommer(_ base: BaseDonnees, en nom: String) throws {
        let n = try verifierNom(nom, sauf: base.id)
        guard let i = bases.firstIndex(where: { $0.id == base.id }) else { return }
        bases[i].nom = n
        if courante.id == base.id { courante.nom = n }
        try enregistrerRegistre()
    }

    /// Change la couleur des libellés d'une base (`nil` pour revenir aux couleurs du système).
    func changerCouleur(_ base: BaseDonnees, en couleur: String?) throws {
        guard let i = bases.firstIndex(where: { $0.id == base.id }) else { return }
        bases[i].couleur = couleur
        if courante.id == base.id { courante.couleur = couleur }
        try enregistrerRegistre()
    }

    /// Supprime définitivement une base et ses fichiers. La base ouverte ne peut pas être supprimée.
    func supprimer(_ base: BaseDonnees) throws {
        guard base.id != courante.id else { throw Erreur.baseOuverte }
        bases.removeAll { $0.id == base.id }
        conteneursOuverts[base.id] = nil
        try enregistrerRegistre()
        let url = dossier.appending(path: base.fichier)
        for suffixe in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffixe))
        }
        try? FileManager.default.removeItem(at: dossierPieces(base))
    }

    /// Emplacement du fichier d'une base (pour l'afficher ou la sauvegarder).
    func emplacement(_ base: BaseDonnees) -> URL { dossier.appending(path: base.fichier) }

    /// Dossier des pièces volumineuses (PDF archivés) que SwiftData range à côté du fichier de la base.
    func dossierPieces(_ base: BaseDonnees) -> URL {
        let nom = "." + (base.fichier as NSString).deletingPathExtension + "_SUPPORT"
        return dossier.appending(path: nom)
    }

    /// Enregistre les modifications en cours de la base ouverte (avant une sauvegarde).
    func enregistrerCourante() throws {
        try conteneur.mainContext.save()
    }

    /// Ajoute une base à partir d'une copie de fichier (restauration d'une sauvegarde).
    /// La base est vérifiée à l'ouverture ; elle n'est pas ouverte. Rien n'est écrasé.
    @discardableResult
    func importer(fichier: URL, pieces: URL?, nom: String) throws -> BaseDonnees {
        let n = try verifierNom(nom)
        let base = BaseDonnees(id: UUID(), nom: n, fichier: "Base-\(UUID().uuidString).store", dateCreation: Date())
        let fm = FileManager.default
        do {
            try fm.copyItem(at: fichier, to: emplacement(base))
            if let pieces, fm.fileExists(atPath: pieces.path) {
                try fm.copyItem(at: pieces, to: dossierPieces(base))
            }
            let c = try Self.ouvrirConteneur(base, dossier: dossier, schema: schema)
            _ = try c.mainContext.fetchCount(FetchDescriptor<Entreprise>())
        } catch {
            try? fm.removeItem(at: emplacement(base))
            try? fm.removeItem(at: dossierPieces(base))
            throw error
        }
        bases.append(base)
        try enregistrerRegistre()
        return base
    }

    /// Premier nom libre de la forme « Principale (restaurée) », « Principale (restaurée 2) »…
    func nomLibre(_ souhaite: String) -> String {
        var nom = souhaite
        var n = 2
        while bases.contains(where: { $0.nom.compare(nom, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            nom = "\(souhaite) \(n)"; n += 1
        }
        return nom
    }
}

import CoreData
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
        case nomVide, nomPris(String), baseOuverte, ouvertureImpossible(nom: String, fichier: URL, detail: String)
        var errorDescription: String? {
            switch self {
            case .nomVide: "Donnez un nom à la base."
            case .nomPris(let nom): "Une base s'appelle déjà « \(nom) »."
            case .baseOuverte: "On ne peut pas supprimer la base ouverte : ouvrez-en une autre d'abord."
            case .ouvertureImpossible(let nom, _, let detail):
                "La base « \(nom) » n'a pas pu être ouverte. Son fichier est toujours sur le Mac. Elle vient peut-être d'une version plus récente de FactuMac : dans ce cas, installez la dernière version.\n\nDétail : \(detail)"
            }
        }
    }

    static let nomDemo = "Démo"
    private static let nomRegistre = "FactuMac-bases.json"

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
    /// Coffres dont il faut retirer les clés d'une base supprimée.
    @ObservationIgnored private let coffres: [any CoffreCles]
    @ObservationIgnored private let schema = Schema(SchemaFactuMac.modeles)
    @ObservationIgnored private var registre: URL { dossier.appending(path: Self.nomRegistre) }

    init(dossier: URL = .applicationSupportDirectory, preferences: UserDefaults = .standard,
         coffres: [any CoffreCles] = [Trousseau.stripe, Trousseau.superPDP], ouvrirDemo: Bool = false) throws {
        self.dossier = dossier
        self.preferences = preferences
        self.coffres = coffres
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)

        var avertissement: String?
        var liste: [BaseDonnees] = []
        let fichierRegistre = dossier.appending(path: Self.nomRegistre)
        if FileManager.default.fileExists(atPath: fichierRegistre.path) {
            do {
                liste = try Self.decodeur.decode([BaseDonnees].self, from: Data(contentsOf: fichierRegistre))
            } catch {
                // Liste abîmée : elle est mise de côté et les bases sont retrouvées par leurs fichiers.
                try? FileManager.default.moveItem(at: fichierRegistre,
                                                  to: dossier.appending(path: "FactuMac-bases illisible \(UUID().uuidString).json"))
                liste = Self.retrouverBases(dans: dossier)
                avertissement = "La liste des bases était illisible. Les bases ont été retrouvées par leurs fichiers ; vous pouvez les renommer dans Base > Gérer les bases."
            }
        }
        if liste.isEmpty {
            // Première ouverture : la base existante (ou nouvelle) devient « Principale ».
            liste = [BaseDonnees(id: UUID(), nom: "Principale", fichier: "default.store", dateCreation: Date())]
        }
        let idMemorise = preferences.string(forKey: "baseCourante").flatMap(UUID.init(uuidString:))
        let choisie = liste.first { $0.id == idMemorise } ?? liste[0]

        // Si la base mémorisée ne s'ouvre pas, une autre est ouverte pour que l'app reste utilisable.
        var ouverte: (base: BaseDonnees, conteneur: ModelContainer)?
        var echec: Erreur?
        for base in [choisie] + liste.filter({ $0.id != choisie.id }) {
            do {
                let (c, message) = try Self.ouvrirOuConvertir(base, dossier: dossier, schema: schema)
                ouverte = (base, c)
                avertissement = avertissement ?? message
                break
            } catch {
                echec = echec ?? .ouvertureImpossible(nom: base.nom, fichier: dossier.appending(path: base.fichier),
                                                      detail: error.localizedDescription)
            }
        }
        guard let ouverte else { throw echec ?? .nomVide }
        if let echec {
            avertissement = "\(echec.localizedDescription)\n\nLa base « \(ouverte.base.nom) » est ouverte à la place."
        }

        bases = liste
        courante = ouverte.base
        conteneur = ouverte.conteneur
        conteneursOuverts[ouverte.base.id] = ouverte.conteneur
        derniereErreur = avertissement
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

    /// Ouvre une base. Si elle vient d'une version plus ancienne, SwiftData la convertit sur place, sans retour possible :
    /// une copie restaurable est d'abord rangée dans le dossier interne des sauvegardes.
    private static func ouvrirOuConvertir(_ base: BaseDonnees, dossier: URL,
                                          schema: Schema) throws -> (conteneur: ModelContainer, avertissement: String?) {
        var avertissement: String?
        if !base.estDemo, estAConvertir(dossier.appending(path: base.fichier)) {
            do {
                try copierAvantConversion(base, dossier: dossier)
            } catch {
                avertissement = "La base « \(base.nom) » a été convertie pour cette version, mais sa copie de sécurité n'a pas pu être faite : \(error.localizedDescription)"
            }
        }
        return (try ouvrirConteneur(base, dossier: dossier, schema: schema), avertissement)
    }

    /// Vrai si le fichier a été écrit avec un autre modèle de données que celui de cette version.
    static func estAConvertir(_ fichier: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: fichier.path),
              let modele = NSManagedObjectModel.makeManagedObjectModel(for: SchemaFactuMac.modeles),
              let fiche = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: fichier) else { return false }
        return !modele.isConfiguration(withName: nil, compatibleWithStoreMetadata: fiche)
    }

    private static func copierAvantConversion(_ base: BaseDonnees, dossier: URL) throws {
        let destination = dossier.appending(path: "Sauvegardes", directoryHint: .isDirectory)
        // Une seule copie par version, même si l'ouverture échoue et recommence.
        let dejaFaite = Sauvegardes.lister(dans: destination).contains {
            $0.fiche.baseID == base.id && $0.fiche.avantMiseAJour == true && $0.fiche.version == Bundle.main.versionLisible
        }
        guard !dejaFaite else { return }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        _ = try Sauvegardes.ecrire(base, fichier: dossier.appending(path: base.fichier), pieces: dossierPieces(base, dans: dossier),
                                   vers: destination, date: Date(), avantMiseAJour: true)
    }

    /// Bases présentes dans le dossier, quand leur liste est perdue.
    private static func retrouverBases(dans dossier: URL) -> [BaseDonnees] {
        let fichiers = ((try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.pathExtension == "store" }
            .map { (nom: $0.lastPathComponent, date: (try? $0.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()) }
            .sorted { $0.date < $1.date }
        let principale = fichiers.filter { $0.nom == "default.store" }
            .map { BaseDonnees(id: UUID(), nom: "Principale", fichier: $0.nom, dateCreation: $0.date) }
        let autres = fichiers.filter { $0.nom.hasPrefix("Base-") }.enumerated()
            .map { BaseDonnees(id: UUID(), nom: "Base retrouvée \($0.offset + 1)", fichier: $0.element.nom, dateCreation: $0.element.date) }
        return principale + autres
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
            let (c, avertissement) = try Self.ouvrirOuConvertir(base, dossier: dossier, schema: schema)
            conteneur = c
            conteneursOuverts[base.id] = c
            if let avertissement { derniereErreur = avertissement }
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
        for coffre in coffres { coffre.supprimer(base: base.id) }
        preferences.removeObject(forKey: EtatSuperPDP.cleCurseurs(base.id))
    }

    /// Emplacement du fichier d'une base (pour l'afficher ou la sauvegarder).
    func emplacement(_ base: BaseDonnees) -> URL { dossier.appending(path: base.fichier) }

    /// Dossier des pièces volumineuses (PDF archivés) que SwiftData range à côté du fichier de la base.
    func dossierPieces(_ base: BaseDonnees) -> URL { Self.dossierPieces(base, dans: dossier) }

    private static func dossierPieces(_ base: BaseDonnees, dans dossier: URL) -> URL {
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

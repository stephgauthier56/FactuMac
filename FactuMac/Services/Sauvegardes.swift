import Foundation
import Observation
import SQLite3

/// Fiche décrivant une sauvegarde, écrite dans son dossier (`sauvegarde.json`).
struct FicheSauvegarde: Codable, Hashable {
    var baseID: UUID
    var nomBase: String
    var date: Date
    /// Version de l'app qui a écrit la sauvegarde.
    var version: String
    /// Copie faite avant la conversion de la base par une nouvelle version.
    var avantMiseAJour: Bool?
}

/// Une sauvegarde trouvée sur le disque.
struct SauvegardeTrouvee: Identifiable, Hashable {
    var dossier: URL
    var fiche: FicheSauvegarde
    var id: URL { dossier }
}

/// Sauvegarde datée des bases réelles (les bases de démonstration sont ignorées) vers un dossier
/// choisi par l'utilisateur (iCloud Drive conseillé), avec rotation et restauration.
///
/// Une sauvegarde est un dossier « FactuMac Principale 2026-12-17 20h37 » qui contient :
/// - `base.store` : copie cohérente de la base (SQLite `VACUUM INTO`, journal WAL compris) ;
/// - `Pièces/` : les PDF archivés, si la base en a ;
/// - `sauvegarde.json` : la base d'origine, la date et la version de l'app.
@MainActor
@Observable
final class Sauvegardes {
    enum Erreur: LocalizedError {
        case copie(String), pasUneSauvegarde, dossierInaccessible
        var errorDescription: String? {
            switch self {
            case .copie(let m): "La copie de la base a échoué : \(m)"
            case .pasUneSauvegarde: "Ce dossier n'est pas une sauvegarde FactuMac (fichier sauvegarde.json absent)."
            case .dossierInaccessible: "Le dossier de sauvegarde choisi est introuvable (disque débranché ou iCloud Drive désactivé ?). La sauvegarde a été faite dans le dossier interne de l'app."
            }
        }
    }

    enum Cles {
        static let automatique = "sauvegardeAutomatique"
        static let intervalleJours = "sauvegardeIntervalleJours"
        static let conserver = "sauvegardeConserver"
        static let signet = "sauvegardeSignetDossier"
        static let derniere = "sauvegardeDerniere"
    }

    nonisolated static let nomFiche = "sauvegarde.json"
    nonisolated static let nomFichierBase = "base.store"
    nonisolated static let nomPieces = "Pièces"

    var automatique: Bool { didSet { preferences.set(automatique, forKey: Cles.automatique) } }
    /// Nombre de jours entre deux sauvegardes automatiques (1 = chaque jour).
    var intervalleJours: Int { didSet { preferences.set(intervalleJours, forKey: Cles.intervalleJours) } }
    /// Nombre de sauvegardes gardées par base ; les plus anciennes sont effacées.
    var conserver: Int { didSet { preferences.set(conserver, forKey: Cles.conserver) } }
    private(set) var derniere: Date?
    private(set) var enCours = false
    /// Dernier problème rencontré (affiché dans les Réglages) ; `nil` si la dernière sauvegarde a réussi.
    var derniereErreur: String?
    /// Dossier choisi par l'utilisateur ; `nil` = dossier interne de l'app.
    private(set) var dossierChoisi: URL?

    @ObservationIgnored private let bases: GestionBases
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored let dossierInterne: URL
    @ObservationIgnored private var boucle: Task<Void, Never>?

    init(bases: GestionBases, preferences: UserDefaults = .standard,
         dossierInterne: URL = URL.applicationSupportDirectory.appending(path: "Sauvegardes")) {
        self.bases = bases
        self.preferences = preferences
        self.dossierInterne = dossierInterne
        preferences.register(defaults: [Cles.automatique: true, Cles.intervalleJours: 1, Cles.conserver: 30])
        automatique = preferences.bool(forKey: Cles.automatique)
        intervalleJours = max(1, preferences.integer(forKey: Cles.intervalleJours))
        conserver = max(1, preferences.integer(forKey: Cles.conserver))
        derniere = preferences.object(forKey: Cles.derniere) as? Date
        dossierChoisi = resoudreSignet()
    }

    // MARK: - Dossier de destination

    /// iCloud Drive de l'utilisateur (le vrai dossier personnel, pas celui du bac à sable).
    nonisolated static var iCloudDrive: URL? {
        guard let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir else { return nil }
        let url = URL(fileURLWithPath: String(cString: dir))
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var estDansICloud: Bool {
        guard let d = dossierChoisi?.standardizedFileURL.path else { return false }
        return d.contains("/Mobile Documents/")
    }

    /// Mémorise le dossier choisi dans le panneau d'ouverture (signet de sécurité du bac à sable).
    func choisirDossier(_ url: URL) throws {
        let signet = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        preferences.set(signet, forKey: Cles.signet)
        dossierChoisi = url
        derniereErreur = nil
    }

    private func resoudreSignet() -> URL? {
        guard let data = preferences.data(forKey: Cles.signet) else { return nil }
        var perime = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &perime) else { return nil }
        if perime, let neuf = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            preferences.set(neuf, forKey: Cles.signet)
        }
        return url
    }

    /// Exécute `action` avec l'accès au dossier de destination : le dossier choisi s'il est joignable,
    /// sinon le dossier interne (`repli` vaut alors `true` si un dossier avait été choisi).
    private func avecDestination<T>(_ action: (URL) throws -> T) throws -> (valeur: T, repli: Bool) {
        if let d = dossierChoisi {
            let acces = d.startAccessingSecurityScopedResource()
            defer { if acces { d.stopAccessingSecurityScopedResource() } }
            var estDossier: ObjCBool = false
            if FileManager.default.fileExists(atPath: d.path, isDirectory: &estDossier), estDossier.boolValue {
                return (try action(d), false)
            }
        }
        try FileManager.default.createDirectory(at: dossierInterne, withIntermediateDirectories: true)
        return (try action(dossierInterne), dossierChoisi != nil)
    }

    // MARK: - Sauvegarde

    /// Sauvegarde automatique si elle est due (au lancement, puis toutes les heures).
    func demarrer() {
        guard boucle == nil, NSClassFromString("XCTestCase") == nil else { return }
        boucle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                self?.sauvegarderSiDue()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    var estDue: Bool {
        guard automatique else { return false }
        guard let derniere else { return true }
        return Date().timeIntervalSince(derniere) >= Double(intervalleJours) * 86_400 - 600
    }

    func sauvegarderSiDue() {
        guard estDue, !enCours else { return }
        _ = try? sauvegarderMaintenant()
    }

    /// Sauvegarde toutes les bases réelles maintenant. Renvoie les dossiers créés.
    @discardableResult
    func sauvegarderMaintenant(date: Date = Date()) throws -> [URL] {
        enCours = true
        defer { enCours = false }
        do {
            try? bases.enregistrerCourante()
            let (crees, repli) = try avecDestination { dest in try sauvegarderTout(vers: dest, date: date) }
            noterReussite(date)
            derniereErreur = repli ? Erreur.dossierInaccessible.localizedDescription : nil
            return crees
        } catch {
            derniereErreur = error.localizedDescription
            throw error
        }
    }

    private func noterReussite(_ date: Date) {
        derniere = date
        preferences.set(date, forKey: Cles.derniere)
    }

    private func sauvegarderTout(vers dest: URL, date: Date) throws -> [URL] {
        var crees: [URL] = []
        for base in bases.bases where !base.estDemo {
            crees.append(try sauvegarder(base, vers: dest, date: date))
            try nettoyer(base, dans: dest)
        }
        return crees
    }

    private static let formatDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "yyyy-MM-dd HH'h'mm"
        return f
    }()

    private func sauvegarder(_ base: BaseDonnees, vers dest: URL, date: Date) throws -> URL {
        try Self.ecrire(base, fichier: bases.emplacement(base), pieces: bases.dossierPieces(base), vers: dest, date: date)
    }

    /// Écrit la sauvegarde d'une base dans `dest`. `avantMiseAJour` : copie faite avant de convertir la base
    /// au format d'une nouvelle version ; elle n'est jamais effacée par la rotation.
    static func ecrire(_ base: BaseDonnees, fichier: URL, pieces: URL, vers dest: URL, date: Date,
                       avantMiseAJour: Bool = false) throws -> URL {
        let fm = FileManager.default
        let nom = "FactuMac \(base.nom.nomFichierSur) \(avantMiseAJour ? "avant mise à jour " : "")\(formatDate.string(from: date))"
        var dossier = dest.appending(path: nom, directoryHint: .isDirectory)
        var n = 2
        while fm.fileExists(atPath: dossier.path) {
            dossier = dest.appending(path: "\(nom) (\(n))", directoryHint: .isDirectory)
            n += 1
        }

        // Copie cohérente dans un dossier temporaire, puis recopie d'un bloc : jamais de sauvegarde à moitié écrite.
        let tmp = fm.temporaryDirectory.appending(path: "FactuMac-sauvegarde-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        try copierBase(fichier, vers: tmp.appending(path: nomFichierBase))
        if fm.fileExists(atPath: pieces.path) {
            try fm.copyItem(at: pieces, to: tmp.appending(path: nomPieces))
        }
        let fiche = FicheSauvegarde(baseID: base.id, nomBase: base.nom, date: date, version: Bundle.main.versionLisible,
                                    avantMiseAJour: avantMiseAJour ? true : nil)
        try encodeur.encode(fiche).write(to: tmp.appending(path: nomFiche))

        try fm.copyItem(at: tmp, to: dossier)
        return dossier
    }

    /// Copie une base SQLite ouverte (journal WAL compris) en un seul fichier cohérent.
    nonisolated static func copierBase(_ source: URL, vers cible: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw Erreur.copie("fichier introuvable (\(source.lastPathComponent))")
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(source.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            let m = db.map { String(cString: sqlite3_errmsg($0)) } ?? "ouverture impossible"
            sqlite3_close(db)
            throw Erreur.copie(m)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 5000)
        let chemin = cible.path.replacingOccurrences(of: "'", with: "''")
        guard sqlite3_exec(db, "VACUUM INTO '\(chemin)'", nil, nil, nil) == SQLITE_OK else {
            throw Erreur.copie(String(cString: sqlite3_errmsg(db)))
        }
    }

    /// Garde les `conserver` sauvegardes les plus récentes de la base, efface les autres.
    private func nettoyer(_ base: BaseDonnees, dans dest: URL) throws {
        let liste = Self.lister(dans: dest).filter { $0.fiche.baseID == base.id && $0.fiche.avantMiseAJour != true }
        for ancienne in liste.dropFirst(conserver) {
            try? FileManager.default.removeItem(at: ancienne.dossier)
        }
    }

    // MARK: - Liste et restauration

    /// Sauvegardes présentes dans un dossier, de la plus récente à la plus ancienne.
    nonisolated static func lister(dans dossier: URL) -> [SauvegardeTrouvee] {
        let contenu = (try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)) ?? []
        return contenu.compactMap { url in
            guard let fiche = lireFiche(url) else { return nil }
            return SauvegardeTrouvee(dossier: url, fiche: fiche)
        }
        .sorted { $0.fiche.date > $1.fiche.date }
    }

    nonisolated static func lireFiche(_ dossier: URL) -> FicheSauvegarde? {
        guard let data = try? Data(contentsOf: dossier.appending(path: nomFiche)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(FicheSauvegarde.self, from: data)
    }

    /// Restaure une sauvegarde comme une NOUVELLE base « Nom (restaurée le …) », sans toucher aux bases
    /// existantes. L'utilisateur l'ouvre ensuite, vérifie, et supprime l'ancienne s'il le souhaite.
    @discardableResult
    func restaurer(_ dossier: URL) throws -> BaseDonnees {
        let acces = dossier.startAccessingSecurityScopedResource()
        defer { if acces { dossier.stopAccessingSecurityScopedResource() } }
        let accesDest = dossierChoisi?.startAccessingSecurityScopedResource() ?? false
        defer { if accesDest { dossierChoisi?.stopAccessingSecurityScopedResource() } }

        guard let fiche = Self.lireFiche(dossier) else { throw Erreur.pasUneSauvegarde }
        let jour = fiche.date.formatted(.dateTime.day().month(.twoDigits).year())
        let nom = bases.nomLibre("\(fiche.nomBase) (restaurée du \(jour))")
        return try bases.importer(fichier: dossier.appending(path: Self.nomFichierBase),
                                  pieces: dossier.appending(path: Self.nomPieces),
                                  nom: nom)
    }

    private static let encodeur: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

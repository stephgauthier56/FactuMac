import SwiftUI
import SwiftData

@main
struct FactuMacApp: App {
    /// Lancé avec l'argument `-demo`, l'app travaille sur des données fictives en mémoire,
    /// sans toucher aux vraies données (démonstration, captures d'écran, essais).
    let conteneur: ModelContainer = {
        let demo = CommandLine.arguments.contains("-demo")
        let schema = Schema(SchemaFactuMac.modeles)
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: demo))
            if demo { DonneesDemo.remplir(c.mainContext) }
            return c
        } catch {
            fatalError("Impossible d'ouvrir la base de données : \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
        }
        .modelContainer(conteneur)
    }
}

@MainActor
enum DonneesDemo {
    static func remplir(_ contexte: ModelContext) {
        let e = Entreprise.courante(contexte)
        e.nom = "Camille Exemple"
        e.siret = "73282932000074"
        e.adresse = "1 rue de la Paix"
        e.codePostal = "56000"
        e.ville = "Vannes"
        e.iban = "FR76 3000 6000 0112 3456 7890 189"
        let c = Client()
        c.raisonSociale = "Boulangerie Exemple"
        c.siret = "55203253400646"
        c.adresse = "2 place du Marché"
        c.codePostal = "56000"
        c.ville = "Vannes"
        contexte.insert(c)
        let articles: [(String, String, TypeLigne, String, Decimal)] = [
            ("SITE-VIT", "Création d'un site vitrine", .prestation, "forfait", 1200),
            ("RS-MOIS", "Gestion des réseaux sociaux", .prestation, "mois", 350),
            ("FORM-H", "Formation WordPress", .prestation, "heure", 60),
            ("NDD", "Nom de domaine (1 an)", .frais, "an", 12),
            ("HEB-AN", "Hébergement annuel (au nom du client)", .debours, "", Decimal(string: "89.90")!),
        ]
        for (r, d, t, u, p) in articles {
            contexte.insert(Article(reference: r, designation: d, type: t, unite: u, prixUnitaire: p))
        }
    }
}

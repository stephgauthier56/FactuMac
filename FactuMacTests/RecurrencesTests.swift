import Foundation
import SwiftData
import Testing
@testable import FactuMac

@MainActor
struct RecurrencesTests {
    let contexte: ModelContext
    let client: Client
    let calendrier = Calendar.current

    init() throws {
        contexte = ModelContext(try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let e = Entreprise.courante(contexte)
        e.nom = "Stéphane Exemple"
        e.siret = "73282932000074"
        e.adresse = "1 rue de la Paix"
        e.codePostal = "56000"
        e.ville = "Vannes"
        client = Client()
        client.raisonSociale = "Boulangerie Martin"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        contexte.insert(client)
    }

    private func jour(_ texte: String) -> Date { jourDeTest(texte) }

    private func modele(_ date: String, _ periodicite: Periodicite = .mensuelle) -> FactureRecurrente {
        let r = FactureRecurrente(client: client)
        contexte.insert(r)
        r.objet = "Réseaux sociaux"
        r.periodicite = periodicite
        r.planifier(jour(date))
        let l = r.ajouterLigne(.prestation)
        l.designation = "Forfait"
        l.prixUnitaire = 350
        r.active = true
        return r
    }

    @Test func leQuantiemeSurvitAuxMoisCourts() {
        var d = jour("2027-01-31")
        var dates: [Date] = []
        for _ in 0..<3 {
            d = Recurrences.dateSuivante(apres: d, periodicite: .mensuelle, jourDuMois: 31)
            dates.append(d)
        }
        #expect(dates == [jour("2027-02-28"), jour("2027-03-31"), jour("2027-04-30")])
        #expect(Recurrences.dateSuivante(apres: jour("2028-02-29"), periodicite: .annuelle, jourDuMois: 29) == jour("2029-02-28"))
        #expect(Recurrences.dateSuivante(apres: jour("2026-11-15"), periodicite: .trimestrielle, jourDuMois: 15) == jour("2027-02-15"))
    }

    @Test func periodesFacturees() {
        func p(_ periode: PeriodeFacturee, _ rythme: Periodicite, _ date: String) -> [Date] {
            let r = Recurrences.periode(periode, periodicite: rythme, jourDuMois: 15, le: jour(date))
            return [r.debut, r.fin]
        }
        #expect(p(.moisEnCours, .mensuelle, "2027-02-15") == [jour("2027-02-01"), jour("2027-02-28")])
        #expect(p(.moisEcoules, .trimestrielle, "2027-01-15") == [jour("2026-10-01"), jour("2026-12-31")])
        #expect(p(.dateADate, .annuelle, "2027-03-15") == [jour("2027-03-15"), jour("2028-03-14")])
    }

    @Test func prepareLesBrouillonsManquesSansDoublon() throws {
        let r = modele("2026-11-01")
        let preparees = try Recurrences.preparer(contexte: contexte, jour: jour("2027-01-10"))
        #expect(preparees.count == 3)
        #expect(preparees.map(\.debutPrestation) == [jour("2026-11-01"), jour("2026-12-01"), jour("2027-01-01")])
        #expect(preparees.allSatisfy { !$0.estEmise && $0.numero == nil && $0.client === client && $0.totaux.netAPayer == 350 })
        #expect(r.prochaineDate == jour("2027-02-01"))
        #expect(try Recurrences.preparer(contexte: contexte, jour: jour("2027-01-10")).isEmpty)
        #expect(r.lignes.count == 1)
        #expect(r.factures.count == 3)
    }

    @Test func nePrepareRienAvantLaDateNiSuspendueNiTerminee() throws {
        _ = modele("2027-02-01")
        modele("2026-12-01").active = false
        let finie = modele("2026-12-01")
        finie.dateFin = jour("2026-12-31")
        #expect(try Recurrences.preparer(contexte: contexte, jour: jour("2027-01-15")).count == 1)
        #expect(finie.estTerminee)
    }

    @Test func laRepriseNeFacturePasLaPause() throws {
        let r = modele("2026-06-10")
        r.active = false
        Recurrences.reprendre(r, jour: jour("2026-12-23"))
        #expect(r.active)
        #expect(r.prochaineDate == jour("2027-01-10"))
        // Le jour même de l'échéance, elle est gardée.
        r.active = false
        Recurrences.reprendre(r, jour: jour("2027-01-10"))
        #expect(r.prochaineDate == jour("2027-01-10"))
    }

    @Test func unDeboursResteACompleter() throws {
        let r = modele("2026-12-01", .annuelle)
        let mandat = MandatDebours(client: client, nature: "Hébergement", plafond: 500)
        contexte.insert(mandat)
        let achat = Achat(fournisseur: "OVH", designation: "Hébergement", montant: 90, destination: .debours, client: client)
        contexte.insert(achat)
        let l = r.ajouterLigne(.debours)
        l.reprendre(achat)
        l.referenceFournisseur = "FA-1"
        l.justificatifAuNomDuClient = true
        l.mandat = mandat
        let f = try #require(Recurrences.preparer(contexte: contexte, jour: jour("2026-12-01")).first)
        let copie = try #require(f.lignes.first { $0.type == .debours })
        #expect(copie.mandat === mandat)
        #expect(copie.referenceFournisseur.isEmpty && !copie.justificatifAuNomDuClient && copie.achat == nil)
        #expect(!Validation.problemes(facture: f, entreprise: .courante(contexte)).isEmpty)
        #expect(achat.etatRefacturation == .aRefacturer)
    }

    @Test func depuisUneFacturePuisEmission() throws {
        let f = Facture(client: client)
        contexte.insert(f)
        f.objet = "Maintenance"
        let l = f.ajouterLigne(.prestation)
        l.designation = "Maintenance"
        l.prixUnitaire = 80
        try Emission.emettre(f, entreprise: .courante(contexte), contexte: contexte, le: jour("2026-12-05"))
        let r = Recurrences.depuis(f, contexte: contexte, jour: jour("2026-12-23"))
        #expect(!r.active)
        #expect(r.prochaineDate == jour("2027-01-05"))
        #expect(Recurrences.problemes(r).isEmpty)
        r.active = true
        let brouillon = try #require(Recurrences.preparer(contexte: contexte, jour: jour("2027-01-05")).first)
        try Emission.emettre(brouillon, entreprise: .courante(contexte), contexte: contexte, le: jour("2027-01-05"))
        #expect(brouillon.numero == "F-2027-0001")
        // Supprimer le modèle garde les factures.
        contexte.delete(r)
        try contexte.save()
        #expect(try contexte.fetchCount(FetchDescriptor<Facture>()) == 2)
        #expect(brouillon.recurrence == nil)
        #expect(brouillon.lignes.count == 1)
    }
}

/// Minuit, heure locale, du jour donné (« 2027-01-31 »).
func jourDeTest(_ texte: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = Calendar.current.timeZone
    return f.date(from: texte)!
}

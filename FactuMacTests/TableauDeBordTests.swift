import Foundation
import Testing
@testable import FactuMac

struct TableauDeBordTests {
    let calendrier = Calendar.current

    private func jour(_ texte: String) -> Date {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = calendrier.timeZone
        return f.date(from: texte)!
    }

    private func paiement(_ montant: Decimal, le date: String) -> Paiement {
        Paiement(facture: nil, date: jour(date), montant: montant, mode: .virement)
    }

    @Test func recettesDuMoisEtDeLAnnee() {
        let t = TableauDeBord(jour: jour("2026-12-15"), paiements: [
            paiement(100, le: "2026-12-02"),
            paiement(50, le: "2026-11-10"),
            paiement(30, le: "2026-11-20"),
            paiement(999, le: "2025-12-02"),
        ], factures: [], devis: [])
        #expect(t.recettesMois == 100)
        #expect(t.recettesMoisPrecedentADate == 50)
        #expect(t.recettesAnnee == 180)
        #expect(t.recettesMensuelles.count == 12)
        #expect(t.recettesMensuelles[10].recettes == 80)
    }

    @Test func prochaineDeclarationMensuelle() {
        let t = TableauDeBord(jour: jour("2026-12-15"), paiements: [paiement(100, le: "2026-10-05")], factures: [], devis: [])
        // Octobre non déclaré : c'est lui qui est proposé.
        let p = t.prochaineDeclaration(periodicite: .mensuelle, declarees: [], debutActivite: nil)
        #expect(p?.cle == "2026-10")
        // Octobre et novembre déclarés : période en cours.
        let q = t.prochaineDeclaration(periodicite: .mensuelle, declarees: ["2026-10", "2026-11"], debutActivite: nil)
        #expect(q?.cle == "2026-12")
    }

    @Test func sansActiviteSeulementLaPeriodeEnCours() {
        let t = TableauDeBord(jour: jour("2026-12-15"), paiements: [], factures: [], devis: [])
        let p = t.prochaineDeclaration(periodicite: .trimestrielle, declarees: [], debutActivite: nil)
        #expect(p?.cle == "2026-T4")
    }

    @Test func tachesDuJour() {
        let brouillon = Facture()
        let t = TableauDeBord(jour: jour("2026-12-15"), paiements: [paiement(100, le: "2026-10-05")],
                              factures: [brouillon], devis: [])
        let taches = t.taches(periodicite: .mensuelle, declarees: [], debutActivite: nil)
        #expect(taches.count == 2)
        // La déclaration d'octobre, en retard, passe en premier.
        if case .urssaf(let p, let retard) = taches.first {
            #expect(p.cle == "2026-10")
            #expect(retard)
        } else {
            Issue.record("La première tâche devrait être la déclaration URSSAF")
        }
        if case .brouillonFacture = taches.last {} else { Issue.record("Le brouillon devrait être proposé") }
        // Tout déclaré : il ne reste que le brouillon.
        let reste = t.taches(periodicite: .mensuelle, declarees: ["2026-10", "2026-11"], debutActivite: nil)
        #expect(reste.count == 1)
    }
}

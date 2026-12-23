import Foundation
import SwiftData
import Testing
@testable import FactuMac

struct ReleveBancaireTests {
    private let jour = jourDeTest("2026-12-23")

    private func lire(_ texte: String, _ encodage: String.Encoding = .utf8) throws -> [OperationBancaire] {
        try ReleveBancaire.lire(texte.data(using: encodage)!, jour: jour)
    }

    private let ofx = """
    OFXHEADER:100
    DATA:OFXSGML
    ENCODING:USASCII
    CHARSET:1252

    <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>EUR
    <BANKACCTFROM><BANKID>12345<ACCTID>00012345678<ACCTTYPE>CHECKING</BANKACCTFROM>
    <BANKTRANLIST>
    <STMTTRN>
    <TRNTYPE>CREDIT
    <DTPOSTED>20261215120000[+1:CET]
    <TRNAMT>+350.00
    <FITID>0001
    <NAME>VIR SEPA BOULANGERIE MARTIN
    <MEMO>Réglement F-2026-0012 &amp; merci
    </STMTTRN>
    <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261216<TRNAMT>-12,50<FITID>0002<NAME>CB OVH</STMTTRN>
    <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261217<TRNAMT>80,5<FITID>0001<NAME>WERO DE M DUPONT</STMTTRN>
    <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20270105<TRNAMT>999.00<FITID>0009<NAME>A VENIR</STMTTRN>
    </BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
    """

    @Test func lectureOFX() throws {
        for encodage in [String.Encoding.utf8, .windowsCP1252] {
            let o = try lire(ofx, encodage)
            #expect(o.map(\.montant) == [Decimal(string: "80.5")!, 350])
            #expect(o[1].date == jourDeTest("2026-12-15"))
            #expect(o[1].libelle == "VIR SEPA BOULANGERIE MARTIN · Réglement F-2026-0012 & merci")
            #expect(o.map(\.mode) == [.wero, .virement])
        }
        // Même contenu, mêmes identifiants ; un FITID réutilisé ne confond pas deux opérations.
        #expect(try lire(ofx).map(\.id) == lire(ofx).map(\.id))
        #expect(Set(try lire(ofx).map(\.id)).count == 2)
        #expect(throws: ReleveBancaire.Erreur.devise("USD")) {
            try lire(ofx.replacingOccurrences(of: "<CURDEF>EUR", with: "<CURDEF>USD"))
        }
    }

    @Test func lectureCSVDebitCredit() throws {
        let csv = """
        Compte n° 123;;;;
        Solde au 20/12/2026;1 234,56 €;;;
        Date;Date de valeur;Libellé;Débit euros;Crédit euros
        15/12/2026;16/12/2026;"VIREMENT DE MARTIN
        FACTURE ""12""\";;1\u{a0}350,00
        16/12/2026;16/12/2026;CB OVH;-12,50;
        17/12/2026;17/12/2026;VIR X;;50,00
        17/12/2026;17/12/2026;VIR X;;50,00
        """
        let o = try lire(csv, .windowsCP1252)
        #expect(o.map(\.montant) == [50, 50, 1350])
        #expect(o[2].date == jourDeTest("2026-12-15"))
        #expect(o[2].libelle == "VIREMENT DE MARTIN FACTURE \"12\"")
        #expect(Set(o.map(\.id)).count == 3)
    }

    @Test func lectureCSVMontantSigne() throws {
        let csv = "dateOp,dateVal,label,amount,currency\r\n2026-12-15,2026-12-16,\"VIR MARTIN, FACTURE\",\"1,350.00\",EUR\r\n2026-12-16,2026-12-16,CB,-12.50,EUR\r\n2026-12-17,2026-12-17,PAYPAL,10.00,USD\r\n"
        let o = try lire(csv)
        #expect(o.count == 1)
        #expect(o.first?.montant == 1350)
        #expect(o.first?.libelle == "VIR MARTIN, FACTURE")
    }

    @Test func fichiersRefuses() {
        #expect(throws: ReleveBancaire.Erreur.illisible) { try lire("bonjour") }
        #expect(throws: ReleveBancaire.Erreur.colonnes) { try lire("a;b;c\n1;2;3") }
        #expect(throws: ReleveBancaire.Erreur.aucuneOperation) { try lire("Date;Libellé;Montant\n15/12/2026;CB;-3,00") }
        #expect(throws: ReleveBancaire.Erreur.illisible) { try ReleveBancaire.lire(Data([0x50, 0x4B, 0, 0, 1])) }
    }

    @Test func montants() {
        let attendus: [(String, String)] = [("1 234,56", "1234.56"), ("+350.00", "350"), ("-12,5 €", "-12.5"), ("1.234,56", "1234.56"),
                                            ("1,234.56", "1234.56"), ("1.234", "1234"), ("350", "350"), ("0,50 EUR", "0.5")]
        for (texte, valeur) in attendus { #expect(ReleveBancaire.montant(texte) == Decimal(string: valeur)!, "\(texte)") }
        #expect(ReleveBancaire.montant("abc") == nil)
        #expect(ReleveBancaire.montant("") == nil)
    }
}

@MainActor
struct RapprochementTests {
    let contexte: ModelContext

    init() throws {
        contexte = ModelContext(try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                                   configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let e = Entreprise.courante(contexte)
        e.nom = "Stéphane Exemple"
        e.siret = "73282932000074"
        e.adresse = "1 rue de la Paix"
        e.codePostal = "56000"
        e.ville = "Vannes"
    }

    private func facture(_ nom: String, _ montant: Decimal, le date: String = "2026-12-01") throws -> Facture {
        let c = Client()
        c.raisonSociale = nom
        c.siret = "55203253400646"
        c.adresse = "2 place du Marché"
        c.codePostal = "56000"
        c.ville = "Vannes"
        contexte.insert(c)
        let f = Facture(client: c)
        contexte.insert(f)
        let l = f.ajouterLigne(.prestation)
        l.designation = "Site"
        l.prixUnitaire = montant
        try Emission.emettre(f, entreprise: .courante(contexte), contexte: contexte, le: jourDeTest(date))
        return f
    }

    private func operation(_ libelle: String, _ montant: Decimal, le date: String = "2026-12-15", id: String = UUID().uuidString) -> OperationBancaire {
        OperationBancaire(identifiant: "ofx:" + id, date: jourDeTest(date), montant: montant, libelle: libelle)
    }

    private func proposer(_ o: [OperationBancaire], _ f: [Facture]) throws -> [Rapprochement.Proposition] {
        Rapprochement.propositions(o, factures: f, paiements: try contexte.fetch(FetchDescriptor<Paiement>()))
    }

    @Test func reconnaitParNumeroNomOuMontant() throws {
        let a = try facture("Boulangerie Martin", 350), b = try facture("Garage Émeraude", 120), c = try facture("SARL Dupont", 80)
        let p = try proposer([
            operation("VIR F 2026 0001 ACOMPTE", 100),
            operation("VIR GARAGE EMERAUDE", 120),
            operation("VIREMENT INCONNU", 80),
            operation("REMBOURSEMENT CPAM", 23),
            operation("STRIPE PAYMENTS", 80),
            operation("REF F-2026-0002", 5000),
        ], [a, b, c])
        #expect(p.map(\.avis) == [.sur, .sur, .aVerifier, .inconnu, .versementStripe, .depasse])
        #expect(p[0].facture === a && p[1].facture === b && p[2].facture === c)
    }

    @Test func numeroSuiviDUnChiffre() {
        #expect(!Rapprochement.contient("F-2026-00011", numero: "F-2026-0001"))
        #expect(Rapprochement.contient("Paiement f2026-0001.", numero: "F-2026-0001"))
        #expect(!Rapprochement.contient("Paiement", numero: nil))
    }

    @Test func deuxMensualitesIdentiques() throws {
        let a = try facture("Boulangerie Martin", 350, le: "2026-11-01"), b = try facture("Boulangerie Martin", 350, le: "2026-12-01")
        let p = try proposer([operation("VIR MARTIN", 350, le: "2026-12-20"), operation("VIR MARTIN", 350, le: "2026-12-10")], [b, a])
        // La plus ancienne somme règle la plus ancienne facture, et chaque facture n'est proposée qu'une fois.
        #expect(p[1].facture === a && p[1].avis == .aVerifier)
        #expect(p[0].facture === b)
    }

    @Test func unDeuxiemeImportNePointeRien() throws {
        let f = try facture("Boulangerie Martin", 350)
        let o = operation("VIR MARTIN", 350, id: "abc")
        let bilan = Rapprochement.pointer([.init(operation: o, facture: f, mode: .virement)], contexte: contexte)
        #expect(bilan.erreurs.isEmpty)
        let paiement = try #require(bilan.encaissements.first)
        #expect(paiement.date == o.date && paiement.identifiantBancaire == o.identifiant && paiement.reference == "VIR MARTIN")
        #expect(f.resteDu == 0)
        let autre = try facture("Boulangerie Martin", 350)
        #expect(try proposer([o], [f, autre]).first?.avis == .dejaPointe)
        // Écriture annulée : l'opération peut être pointée de nouveau.
        try Encaissement.annuler(paiement, contexte: contexte)
        #expect(try proposer([o], [f, autre]).first?.avis != .dejaPointe)
    }

    @Test func paiementDejaSaisiALaMain() throws {
        let f = try facture("Boulangerie Martin", 700)
        try Encaissement.enregistrer(350, sur: f, le: jourDeTest("2026-12-13"), mode: .virement, contexte: contexte)
        #expect(try proposer([operation("VIR F-2026-0001", 350)], [f]).first?.avis == .dejaPointe)
        // Trop éloigné dans le temps : c'est un autre paiement.
        #expect(try proposer([operation("VIR F-2026-0001", 350, le: "2026-12-22")], [f]).first?.avis == .sur)
    }

    @Test func unRefusNEmpechePasLesAutres() throws {
        let a = try facture("Boulangerie Martin", 100), b = try facture("Garage Émeraude", 120)
        let bilan = Rapprochement.pointer([
            .init(operation: operation("X", 500), facture: a, mode: .virement),
            .init(operation: operation("Y", 120), facture: b, mode: .wero),
        ], contexte: contexte)
        #expect(bilan.erreurs.count == 1)
        #expect(bilan.encaissements.count == 1)
        #expect(b.resteDu == 0 && a.resteDu == 100)
    }
}

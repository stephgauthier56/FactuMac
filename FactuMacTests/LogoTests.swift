import Foundation
import SwiftData
import CoreGraphics
import ImageIO
import CoreText
import UniformTypeIdentifiers
import Testing
@testable import FactuMac

@MainActor
struct LogoTests {
    let contexte: ModelContext
    let entreprise: Entreprise
    let client: Client
    let date = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!

    init() throws {
        let conteneur = try ModelContainer(for: Schema(SchemaFactuMac.modeles),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        contexte = ModelContext(conteneur)
        entreprise = Entreprise()
        entreprise.nom = "Camille Exemple"
        entreprise.nomCommercial = "Atelier Exemple"
        entreprise.siret = "73282932000074"
        entreprise.adresse = "1 rue de la Paix"
        entreprise.codePostal = "75002"
        entreprise.ville = "Paris"
        entreprise.email = "contact@exemple.fr"
        entreprise.iban = "FR76 3000 6000 0112 3456 7890 189"
        entreprise.bic = "AGRIFRPP"
        entreprise.couleurDocuments = "#1F5C99"
        contexte.insert(entreprise)
        client = Client()
        client.raisonSociale = "Boulangerie Martin & Fils"
        client.siret = "55203253400646"
        client.adresse = "2 place du Marché"
        client.codePostal = "56000"
        client.ville = "Vannes"
        contexte.insert(client)
    }

    /// Logo fictif d'essai : pastille « AE » (et nom en format long) sur fond transparent,
    /// en Display P3 et 16 bits, ce que la préparation doit ramener à du sRGB 8 bits opaque.
    static func imageEssai(largeur: Int, hauteur: Int) -> Data {
        let espace = CGColorSpace(name: CGColorSpace.displayP3)!
        let ctx = CGContext(data: nil, width: largeur, height: hauteur, bitsPerComponent: 16, bytesPerRow: 0, space: espace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)!
        let h = CGFloat(hauteur)
        let bleu = CGColor(red: 0.12, green: 0.36, blue: 0.6, alpha: 1)
        ctx.setFillColor(bleu)
        ctx.fillEllipse(in: CGRect(x: h * 0.04, y: h * 0.04, width: h * 0.92, height: h * 0.92))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.6, blue: 0.15, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: h * 0.62, y: h * 0.62, width: h * 0.22, height: h * 0.22))
        func texte(_ s: String, taille: CGFloat, couleur: CGColor, x: CGFloat, y: CGFloat) {
            let police = CTFontCreateWithName("Avenir Next Demi Bold" as CFString, taille, nil)
            let attr = NSAttributedString(string: s, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): police,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): couleur,
            ])
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        }
        texte("AE", taille: h * 0.36, couleur: CGColor(red: 1, green: 1, blue: 1, alpha: 1), x: h * 0.2, y: h * 0.36)
        if largeur >= hauteur * 2 {
            texte("Atelier", taille: h * 0.22, couleur: bleu, x: h * 1.08, y: h * 0.53)
            texte("Exemple", taille: h * 0.22, couleur: CGColor(red: 0.95, green: 0.6, blue: 0.15, alpha: 1), x: h * 1.08, y: h * 0.25)
        }
        let sortie = NSMutableData()
        let dest = CGImageDestinationCreateWithData(sortie, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return sortie as Data
    }

    private func image(_ donnees: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(donnees as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test func formatsCarreEtLongConserves() throws {
        let carre = try image(LogoEntreprise.preparer(Self.imageEssai(largeur: 500, hauteur: 500)))
        #expect((carre.width, carre.height) == (500, 500))
        let long = try image(LogoEntreprise.preparer(Self.imageEssai(largeur: 1000, hauteur: 500)))
        #expect((long.width, long.height) == (1000, 500))
    }

    @Test func grandeImageReduiteSansDeformation() throws {
        let i = try image(LogoEntreprise.preparer(Self.imageEssai(largeur: 3000, hauteur: 1500)))
        #expect((i.width, i.height) == (1000, 500))
        let carre = try image(LogoEntreprise.preparer(Self.imageEssai(largeur: 2000, hauteur: 2000)))
        #expect((carre.width, carre.height) == (500, 500))
    }

    @Test func logoOpaqueSRGB8Bits() throws {
        let i = try image(LogoEntreprise.preparer(Self.imageEssai(largeur: 1000, hauteur: 500)))
        #expect(i.bitsPerComponent == 8)
        #expect([.none, .noneSkipLast, .noneSkipFirst].contains(i.alphaInfo))
        #expect(i.colorSpace?.name == CGColorSpace.sRGB)
    }

    @Test func fichierNonImageRefuse() {
        #expect(throws: LogoEntreprise.Erreur.self) { try LogoEntreprise.preparer(Data("pas une image".utf8)) }
    }

    @Test func tailleSurLaPage() {
        #expect(LogoEntreprise.tailleAffichage(CGSize(width: 500, height: 500)) == CGSize(width: 56, height: 56))
        #expect(LogoEntreprise.tailleAffichage(CGSize(width: 1000, height: 500)) == CGSize(width: 112, height: 56))
        #expect(LogoEntreprise.tailleAffichage(CGSize(width: 1000, height: 250)) == CGSize(width: 112, height: 28))
    }

    /// Dictionnaires des images du PDF (texte entre « /Subtype /Image » et « stream »).
    private func dictionnairesImages(_ pdf: Data) -> [String] {
        let texte = String(decoding: pdf.map { $0 < 0x80 ? $0 : 0x3F }, as: UTF8.self)
        var r: [String] = []
        var reste = texte[...]
        while let i = reste.range(of: "/Subtype /Image") {
            let debut = reste[..<i.lowerBound].range(of: "<<", options: .backwards)?.lowerBound ?? i.lowerBound
            let fin = reste[i.upperBound...].range(of: "stream")?.lowerBound ?? reste.endIndex
            r.append(String(reste[debut..<fin]))
            reste = reste[fin...]
        }
        return r
    }

    private func archiver(_ pdf: Data?, _ nom: String) {
        let dossier = FileManager.default.temporaryDirectory.appending(path: "Logo-essais", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        try? pdf?.write(to: dossier.appending(path: "\(nom).pdf"))
        print("PDF d'essai avec logo : \(dossier.appending(path: "\(nom).pdf").path)")
    }

    @Test(arguments: [(500, 500), (1000, 500)])
    func factureFacturXAvecLogo(largeur: Int, hauteur: Int) throws {
        entreprise.logo = try LogoEntreprise.preparer(Self.imageEssai(largeur: largeur, hauteur: hauteur))
        let f = Facture(client: client)
        contexte.insert(f)
        f.objet = "Identité visuelle"
        f.debutPrestation = date
        let l = f.ajouterLigne(.prestation)
        l.designation = "Création du logo"
        l.prixUnitaire = 800
        try Emission.emettre(f, entreprise: entreprise, contexte: contexte, le: date)
        archiver(f.pdf, "facture-logo-\(largeur)x\(hauteur)")

        let pdf = try #require(f.pdf)
        #expect(FacturX.estFacturX(pdf))
        let images = dictionnairesImages(pdf)
        #expect(images.count == 1)
        for d in images {
            // Règles PDF/A sur les images : pas d'interpolation, pas d'images de remplacement ;
            // et ici ni masque de transparence ni 16 bits.
            #expect(!d.contains("/Interpolate true"))
            #expect(!d.contains("/Alternates"))
            #expect(!d.contains("/SMask"))
            #expect(!d.contains("/BitsPerComponent 16"))
        }
    }

    @Test func devisAvecLogo() throws {
        entreprise.logo = try LogoEntreprise.preparer(Self.imageEssai(largeur: 1000, hauteur: 500))
        let d = Devis(client: client)
        contexte.insert(d)
        d.objet = "Identité visuelle"
        let l = d.ajouterLigne(.prestation)
        l.designation = "Création du logo"
        l.prixUnitaire = 800
        let pdf = RenduPDF.pdf(ContenuDocument(devis: d, entreprise: entreprise))
        archiver(pdf, "devis-logo")
        #expect(dictionnairesImages(pdf).count == 1)
    }

    @Test func sansLogoAucuneImage() throws {
        let d = Devis(client: client)
        contexte.insert(d)
        let pdf = RenduPDF.pdf(ContenuDocument(devis: d, entreprise: entreprise))
        #expect(dictionnairesImages(pdf).isEmpty)
    }
}

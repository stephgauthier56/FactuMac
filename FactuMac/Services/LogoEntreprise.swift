import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Préparation du logo importé dans « Mon entreprise » pour les devis et les factures.
///
/// L'image choisie (PNG, JPEG, HEIC, TIFF…) est convertie une fois pour toutes en PNG sRGB 8 bits,
/// posée sur fond blanc et ramenée à 1000 × 500 pixels au plus. Ainsi le PDF ne contient qu'une image
/// opaque dans l'espace de couleur déclaré par le profil PDF/A (sRGB) : pas de masque de transparence,
/// pas de profil CMJN ni de 16 bits, ce qui garde les factures Factur-X conformes à PDF/A-3.
enum LogoEntreprise {
    struct Erreur: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Plus grande taille conservée, en pixels (format long 1000 × 500 ; le carré tient en 500 × 500).
    static let largeurMax = 1000
    static let hauteurMax = 500

    /// Cadre du logo sur la page, en points : un logo carré y occupe 56 × 56,
    /// un logo long (2 pour 1) 112 × 56.
    static let cadrePDF = CGSize(width: 112, height: 56)

    static func preparer(_ donnees: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(donnees as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0 else {
            throw Erreur(message: "Ce fichier n'est pas une image lisible.")
        }
        let echelle = min(1, Double(largeurMax) / Double(image.width), Double(hauteurMax) / Double(image.height))
        let largeur = max(1, Int((Double(image.width) * echelle).rounded()))
        let hauteur = max(1, Int((Double(image.height) * echelle).rounded()))

        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: largeur, height: hauteur, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Erreur(message: "Conversion de l'image impossible.")
        }
        let cadre = CGRect(x: 0, y: 0, width: largeur, height: hauteur)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(cadre)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: cadre)

        guard let resultat = ctx.makeImage() else { throw Erreur(message: "Conversion de l'image impossible.") }
        let sortie = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(sortie, UTType.png.identifier as CFString, 1, nil) else {
            throw Erreur(message: "Conversion de l'image impossible.")
        }
        CGImageDestinationAddImage(destination, resultat, nil)
        guard CGImageDestinationFinalize(destination) else { throw Erreur(message: "Conversion de l'image impossible.") }
        return sortie as Data
    }

    /// Dimensions en pixels d'un logo enregistré.
    static func dimensions(_ donnees: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(donnees as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return CGSize(width: image.width, height: image.height)
    }

    /// Taille d'affichage sur le PDF : le logo entier, au plus grand dans `cadrePDF`.
    static func tailleAffichage(_ pixels: CGSize) -> CGSize {
        guard pixels.width > 0, pixels.height > 0 else { return .zero }
        let echelle = min(cadrePDF.width / pixels.width, cadrePDF.height / pixels.height)
        return CGSize(width: pixels.width * echelle, height: pixels.height * echelle)
    }
}

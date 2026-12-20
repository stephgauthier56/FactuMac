import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// QR code d'un texte (lien de paiement), en noir sur blanc.
enum CodeQR {
    static func image(_ texte: String, module: CGFloat = 8) -> NSImage? {
        let filtre = CIFilter.qrCodeGenerator()
        filtre.message = Data(texte.utf8)
        filtre.correctionLevel = "M"
        guard let sortie = filtre.outputImage?.transformed(by: CGAffineTransform(scaleX: module, y: module)),
              let cg = CIContext().createCGImage(sortie, from: sortie.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: sortie.extent.width, height: sortie.extent.height))
    }
}

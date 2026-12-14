import SwiftUI
import AppKit

/// Conversion entre `Color` et texte hexadécimal « #RRGGBB » (sRGB), pour enregistrer
/// les couleurs choisies dans le panneau de couleurs de macOS.
extension Color {
    /// Couleur lue depuis « #RRGGBB » ; `nil` si le texte est vide ou invalide.
    init?(hex: String?) {
        guard var texte = hex?.trimmingCharacters(in: .whitespaces), !texte.isEmpty else { return nil }
        if texte.hasPrefix("#") { texte.removeFirst() }
        guard texte.count == 6, let valeur = UInt32(texte, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((valeur >> 16) & 0xFF) / 255,
                  green: Double((valeur >> 8) & 0xFF) / 255,
                  blue: Double(valeur & 0xFF) / 255)
    }

    /// Texte « #RRGGBB » de la couleur, convertie en sRGB.
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        func octet(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", octet(c.redComponent), octet(c.greenComponent), octet(c.blueComponent))
    }
}

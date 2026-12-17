import Foundation
import CoreGraphics

/// Transforme le PDF produit par Quartz en PDF/A-3b avec un fichier joint (le XML Factur-X).
///
/// Le PDF d'origine n'est pas réécrit : on lui ajoute une mise à jour incrémentale qui déclare
/// le profil de couleur (sRGB), les métadonnées XMP (identification PDF/A-3 et Factur-X),
/// un nouveau dictionnaire d'informations et le fichier joint (/AF et /EmbeddedFiles).
enum PDFA3 {
    struct Erreur: LocalizedError {
        let message: String
        var errorDescription: String? { "PDF/A-3 : \(message)" }
    }

    struct PieceJointe {
        var nom: String
        var donnees: Data
        var typeMIME: String
        var description: String
        /// Relation du fichier joint avec le document (Alternative, Data, Source…).
        var relation: String
    }

    struct Metadonnees {
        var titre: String
        var auteur: String
        var sujet: String
        var createur = "FactuMac"
        var producteur = "FactuMac"
        var date: Date
        /// Blocs rdf:Description supplémentaires (ex. schéma d'extension Factur-X).
        var xmpSupplementaire = ""
    }

    static func convertir(_ pdf: Data, piece: PieceJointe, meta: Metadonnees) throws -> Data {
        guard let icc = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() as Data? else {
            throw Erreur(message: "profil sRGB introuvable")
        }
        return try convertir(pdf, piece: piece, meta: meta, profilICC: icc)
    }

    static func convertir(_ pdf: Data, piece: PieceJointe, meta: Metadonnees, profilICC: Data) throws -> Data {
        guard let texte = NSString(data: pdf, encoding: String.Encoding.isoLatin1.rawValue) else {
            throw Erreur(message: "lecture impossible")
        }
        let structure = try Structure(texte: texte)

        let n = structure.taille
        let (fichier, filespec, metadata, profil, intention, infos) = (n, n + 1, n + 2, n + 3, n + 4, n + 5)
        let dateDoc = datePDF(meta.date)

        var sortie = pdf
        if sortie.last != 0x0A { sortie.append(0x0A) }
        var positions: [Int: Int] = [:]

        func objet(_ numero: Int, generation: Int = 0, dictionnaire: String, flux: Data? = nil) {
            positions[numero] = sortie.count
            sortie.append(latin1("\(numero) \(generation) obj\n\(dictionnaire)\n"))
            if let flux {
                sortie.append(latin1("stream\n"))
                sortie.append(flux)
                sortie.append(latin1("\nendstream\n"))
            }
            sortie.append(latin1("endobj\n"))
        }

        objet(fichier, dictionnaire: "<< /Type /EmbeddedFile /Subtype /\(nomPDF(piece.typeMIME)) /Params << /Size \(piece.donnees.count) /CreationDate (\(dateDoc)) /ModDate (\(dateDoc)) >> /Length \(piece.donnees.count) >>",
              flux: piece.donnees)
        objet(filespec, dictionnaire: "<< /Type /Filespec /F \(chaine(piece.nom)) /UF \(chaine(piece.nom)) /Desc \(chaine(piece.description)) /AFRelationship /\(piece.relation) /EF << /F \(fichier) 0 R /UF \(fichier) 0 R >> >>")
        let xmp = Data(self.xmp(meta).utf8)
        objet(metadata, dictionnaire: "<< /Type /Metadata /Subtype /XML /Length \(xmp.count) >>", flux: xmp)
        objet(profil, dictionnaire: "<< /N 3 /Length \(profilICC.count) >>", flux: profilICC)
        objet(intention, dictionnaire: "<< /Type /OutputIntent /S /GTS_PDFA1 /OutputConditionIdentifier (sRGB IEC61966-2.1) /Info (sRGB IEC61966-2.1) /RegistryName (http://www.color.org) /DestOutputProfile \(profil) 0 R >>")
        objet(infos, dictionnaire: "<< /Title \(chaine(meta.titre)) /Author \(chaine(meta.auteur)) /Subject \(chaine(meta.sujet)) /Creator \(chaine(meta.createur)) /Producer \(chaine(meta.producteur)) /CreationDate (\(dateDoc)) /ModDate (\(dateDoc)) >>")
        let catalogue = "<< \(structure.corpsCatalogue) /Metadata \(metadata) 0 R /OutputIntents [\(intention) 0 R] /AF [\(filespec) 0 R] /Names << /EmbeddedFiles << /Names [\(chaine(piece.nom)) \(filespec) 0 R] >> >> >>"
        objet(structure.racine, generation: structure.generationRacine, dictionnaire: catalogue)

        // Table de références de la mise à jour : un sous-bloc par suite de numéros contigus.
        let debutXref = sortie.count
        var xref = "xref\n"
        let numeros = positions.keys.sorted()
        var i = 0
        while i < numeros.count {
            var j = i
            while j + 1 < numeros.count && numeros[j + 1] == numeros[j] + 1 { j += 1 }
            xref += "\(numeros[i]) \(j - i + 1)\n"
            for k in i...j {
                let num = numeros[k]
                let gen = num == structure.racine ? structure.generationRacine : 0
                xref += String(format: "%010ld %05ld n \n", positions[num]!, gen)
            }
            i = j + 1
        }
        let idNouveau = nouvelIdentifiant()
        let idOrigine = structure.identifiant ?? idNouveau
        xref += "trailer\n<< /Size \(n + 6) /Root \(structure.racine) \(structure.generationRacine) R /Info \(infos) 0 R /Prev \(structure.debutXref) /ID [<\(idOrigine)> <\(idNouveau)>] >>\n"
        xref += "startxref\n\(debutXref)\n%%EOF\n"
        sortie.append(latin1(xref))
        return sortie
    }

    /// Vrai si le PDF contient déjà un fichier joint de ce nom (repère simple, sans analyse complète).
    static func contientPieceJointe(_ pdf: Data, nom: String) -> Bool {
        pdf.range(of: Data("/UF (\(nom))".utf8)) != nil
    }

    // MARK: - Lecture du PDF d'origine

    private struct Structure {
        var taille: Int
        var racine: Int
        var generationRacine: Int
        var identifiant: String?
        var debutXref: Int
        var corpsCatalogue: String

        init(texte: NSString) throws {
            let fin = texte.range(of: "startxref", options: .backwards)
            guard fin.location != NSNotFound else { throw Erreur(message: "startxref absent") }
            let apres = texte.substring(from: fin.location + fin.length).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let offset = Int(apres.prefix { $0.isNumber }), offset < texte.length else {
                throw Erreur(message: "startxref illisible")
            }
            debutXref = offset

            // Dictionnaire de fin : après « trailer » (table classique) ou celui du flux de références.
            var debutDico = offset
            if texte.substring(with: NSRange(location: offset, length: min(4, texte.length - offset))) == "xref" {
                let t = texte.range(of: "trailer", options: [], range: NSRange(location: offset, length: texte.length - offset))
                guard t.location != NSNotFound else { throw Erreur(message: "trailer absent") }
                debutDico = t.location
            }
            let trailer = try PDFA3.dictionnaire(dans: texte, aPartirDe: debutDico)
            guard trailer.range(of: "/Encrypt") == nil else { throw Erreur(message: "PDF chiffré") }
            guard let size = PDFA3.capture(#"/Size\s+(\d+)"#, dans: trailer).first.flatMap({ Int($0) }) else {
                throw Erreur(message: "/Size absent")
            }
            let root = PDFA3.capture(#"/Root\s+(\d+)\s+(\d+)\s+R"#, dans: trailer)
            guard root.count == 2, let r = Int(root[0]), let g = Int(root[1]) else { throw Erreur(message: "/Root absent") }
            taille = size
            racine = r
            generationRacine = g
            identifiant = PDFA3.capture(#"/ID\s*\[\s*<([0-9A-Fa-f]+)>"#, dans: trailer).first

            // Dernière définition du catalogue.
            let motif = try NSRegularExpression(pattern: #"(?<![0-9])\#(r)\s+\#(g)\s+obj\b"#)
            let trouves = motif.matches(in: texte as String, range: NSRange(location: 0, length: texte.length))
            guard let dernier = trouves.last else { throw Erreur(message: "catalogue introuvable") }
            var dico = try PDFA3.dictionnaire(dans: texte, aPartirDe: dernier.range.location + dernier.range.length)
            guard dico.hasPrefix("<<"), dico.hasSuffix(">>") else { throw Erreur(message: "catalogue illisible") }
            dico = String(dico.dropFirst(2).dropLast(2))
            for cle in ["Metadata", "OutputIntents", "AF", "Names"] where dico.contains("/\(cle)") {
                // Seules les références indirectes simples sont remplacées ; le reste est refusé.
                let avant = dico
                dico = dico.replacingOccurrences(of: #"/\#(cle)\s+\d+\s+\d+\s+R"#, with: "", options: .regularExpression)
                if dico == avant { throw Erreur(message: "catalogue avec /\(cle) déjà défini") }
            }
            corpsCatalogue = dico.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Texte du dictionnaire (« << … >> ») qui commence au premier « << » après la position donnée.
    private static func dictionnaire(dans texte: NSString, aPartirDe debut: Int) throws -> String {
        let ouverture = texte.range(of: "<<", options: [], range: NSRange(location: debut, length: texte.length - debut))
        guard ouverture.location != NSNotFound else { throw Erreur(message: "dictionnaire absent") }
        var i = ouverture.location
        var profondeur = 0
        var parentheses = 0
        while i < texte.length {
            let c = texte.character(at: i)
            if parentheses > 0 {
                if c == 0x5C { i += 2; continue }               // \ échappement
                if c == 0x28 { parentheses += 1 }               // (
                if c == 0x29 { parentheses -= 1 }               // )
                i += 1
                continue
            }
            let suivant = i + 1 < texte.length ? texte.character(at: i + 1) : 0
            if c == 0x28 { parentheses = 1; i += 1; continue }
            if c == 0x3C && suivant == 0x3C { profondeur += 1; i += 2; continue }        // <<
            if c == 0x3E && suivant == 0x3E {                                            // >>
                profondeur -= 1
                i += 2
                if profondeur == 0 { return texte.substring(with: NSRange(location: ouverture.location, length: i - ouverture.location)) }
                continue
            }
            if c == 0x3C {                                                               // <hex>
                let f = texte.range(of: ">", options: [], range: NSRange(location: i, length: texte.length - i))
                i = f.location == NSNotFound ? texte.length : f.location + 1
                continue
            }
            i += 1
        }
        throw Erreur(message: "dictionnaire non terminé")
    }

    private static func capture(_ motif: String, dans texte: String) -> [String] {
        guard let r = try? NSRegularExpression(pattern: motif),
              let m = r.firstMatch(in: texte, range: NSRange(texte.startIndex..., in: texte)) else { return [] }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: texte).map { String(texte[$0]) } }
    }

    // MARK: - Écriture

    private static func latin1(_ s: String) -> Data { s.data(using: .isoLatin1) ?? Data(s.utf8) }

    /// Chaîne PDF en UTF-16BE (hexadécimal) si elle sort de l'ASCII imprimable, littérale sinon.
    static func chaine(_ s: String) -> String {
        if s.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0x7F }) {
            let e = s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "(", with: "\\(")
                .replacingOccurrences(of: ")", with: "\\)")
            return "(\(e))"
        }
        var hex = "<FEFF"
        for u in s.utf16 { hex += String(format: "%04X", u) }
        return hex + ">"
    }

    /// Nom PDF avec les caractères spéciaux codés (« text/xml » → « text#2Fxml »).
    static func nomPDF(_ s: String) -> String {
        var r = ""
        for b in s.utf8 {
            let c = Character(UnicodeScalar(b))
            if b > 0x21 && b < 0x7F && !"#/()<>[]{}%".contains(c) { r.append(c) } else { r += String(format: "#%02X", b) }
        }
        return r
    }

    private static func horodatage(_ format: String, _ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f.string(from: d)
    }

    static func datePDF(_ d: Date) -> String { horodatage("'D:'yyyyMMddHHmmss'Z'", d) }
    static func dateXMP(_ d: Date) -> String { horodatage("yyyy-MM-dd'T'HH:mm:ss'Z'", d) }

    private static func nouvelIdentifiant() -> String {
        (0..<16).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined()
    }

    private static func xmlEchappe(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func xmp(_ m: Metadonnees) -> String {
        let date = dateXMP(m.date)
        return """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/">
        <pdfaid:part>3</pdfaid:part>
        <pdfaid:conformance>B</pdfaid:conformance>
        </rdf:Description>
        <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:format>application/pdf</dc:format>
        <dc:title><rdf:Alt><rdf:li xml:lang="x-default">\(xmlEchappe(m.titre))</rdf:li></rdf:Alt></dc:title>
        <dc:creator><rdf:Seq><rdf:li>\(xmlEchappe(m.auteur))</rdf:li></rdf:Seq></dc:creator>
        <dc:description><rdf:Alt><rdf:li xml:lang="x-default">\(xmlEchappe(m.sujet))</rdf:li></rdf:Alt></dc:description>
        </rdf:Description>
        <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/">
        <xmp:CreatorTool>\(xmlEchappe(m.createur))</xmp:CreatorTool>
        <xmp:CreateDate>\(date)</xmp:CreateDate>
        <xmp:ModifyDate>\(date)</xmp:ModifyDate>
        <xmp:MetadataDate>\(date)</xmp:MetadataDate>
        </rdf:Description>
        <rdf:Description rdf:about="" xmlns:pdf="http://ns.adobe.com/pdf/1.3/">
        <pdf:Producer>\(xmlEchappe(m.producteur))</pdf:Producer>
        </rdf:Description>
        \(m.xmpSupplementaire)
        </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """
    }
}

import Foundation

/// Facture électronique au format Factur-X (profil EN 16931) : le PDF lisible, converti en PDF/A-3,
/// porte en pièce jointe le fichier « factur-x.xml » qui reprend les mêmes données sous forme structurée.
enum FacturX {
    static func pdf(_ visuel: Data, facture: Facture, entreprise: Entreprise, le date: Date = Date()) throws -> Data {
        let xml = FacturXML.xml(facture: facture, entreprise: entreprise)
        let vendeur = Coordonnees.decode(facture.emetteurFige) ?? Coordonnees(entreprise: entreprise)
        let titre = "\(facture.type.libelle) \(facture.numero ?? "")"
        let meta = PDFA3.Metadonnees(
            titre: titre,
            auteur: vendeur.nom,
            sujet: "\(titre) – \(facture.nomClient)",
            date: date,
            xmpSupplementaire: xmpFacturX
        )
        let piece = PDFA3.PieceJointe(nom: FacturXML.nomFichier, donnees: xml, typeMIME: "text/xml",
                                      description: "Factur-X", relation: "Alternative")
        return try PDFA3.convertir(visuel, piece: piece, meta: meta)
    }

    /// Le PDF stocké contient-il déjà les données Factur-X ?
    static func estFacturX(_ pdf: Data?) -> Bool {
        guard let pdf else { return false }
        return PDFA3.contientPieceJointe(pdf, nom: FacturXML.nomFichier)
    }

    /// Extrait le XML joint (pour l'enregistrer à part ou le vérifier).
    static func xml(dans pdf: Data?) -> Data? {
        guard let pdf, estFacturX(pdf),
              let debut = pdf.range(of: Data("<?xml".utf8)),
              let fin = pdf.range(of: Data("</rsm:CrossIndustryInvoice>".utf8), in: debut.lowerBound..<pdf.endIndex) else { return nil }
        return pdf.subdata(in: debut.lowerBound..<fin.upperBound)
    }

    /// Identification Factur-X dans les métadonnées XMP, avec le schéma d'extension exigé par PDF/A.
    private static var xmpFacturX: String {
        let ns = "urn:factur-x:pdfa:CrossIndustryDocument:invoice:1p0#"
        func propriete(_ nom: String, _ description: String) -> String {
            """
            <rdf:li rdf:parseType="Resource">
            <pdfaProperty:name>\(nom)</pdfaProperty:name>
            <pdfaProperty:valueType>Text</pdfaProperty:valueType>
            <pdfaProperty:category>external</pdfaProperty:category>
            <pdfaProperty:description>\(description)</pdfaProperty:description>
            </rdf:li>
            """
        }
        return """
        <rdf:Description rdf:about="" xmlns:fx="\(ns)">
        <fx:DocumentType>INVOICE</fx:DocumentType>
        <fx:DocumentFileName>\(FacturXML.nomFichier)</fx:DocumentFileName>
        <fx:Version>1.0</fx:Version>
        <fx:ConformanceLevel>\(FacturXML.niveauConformite)</fx:ConformanceLevel>
        </rdf:Description>
        <rdf:Description rdf:about="" xmlns:pdfaExtension="http://www.aiim.org/pdfa/ns/extension/" xmlns:pdfaSchema="http://www.aiim.org/pdfa/ns/schema#" xmlns:pdfaProperty="http://www.aiim.org/pdfa/ns/property#">
        <pdfaExtension:schemas>
        <rdf:Bag>
        <rdf:li rdf:parseType="Resource">
        <pdfaSchema:schema>Factur-X PDFA Extension Schema</pdfaSchema:schema>
        <pdfaSchema:namespaceURI>\(ns)</pdfaSchema:namespaceURI>
        <pdfaSchema:prefix>fx</pdfaSchema:prefix>
        <pdfaSchema:property>
        <rdf:Seq>
        \(propriete("DocumentFileName", "name of the embedded XML invoice file"))
        \(propriete("DocumentType", "INVOICE"))
        \(propriete("Version", "The actual version of the Factur-X XML schema"))
        \(propriete("ConformanceLevel", "The conformance level of the embedded Factur-X data"))
        </rdf:Seq>
        </pdfaSchema:property>
        </rdf:li>
        </rdf:Bag>
        </pdfaExtension:schemas>
        </rdf:Description>
        """
    }
}

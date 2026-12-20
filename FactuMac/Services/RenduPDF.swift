import SwiftUI
import CoreGraphics
import AppKit

/// Rendu A4 d'un devis ou d'une facture en PDF vectoriel (texte sélectionnable).
@MainActor
enum RenduPDF {
    static let taillePage = CGSize(width: 595.28, height: 841.89)

    /// Répartit les lignes sur les pages, d'après une estimation des hauteurs en points.
    static func pagination(_ contenu: ContenuDocument) -> [Range<Int>] {
        let utile = taillePage.height - 72 - 30          // marges et bas de page
        let premiere = utile - 250 - 22                    // en-tête complet et titres de colonnes
            - (contenu.logo == nil ? 0 : LogoEntreprise.cadrePDF.height + 8)
        let suivante = utile - 40 - 22                     // en-tête de suite
        func hauteur(_ l: ContenuDocument.LigneImprimee) -> CGFloat {
            l.detail.isEmpty ? 20 : 31
        }
        let mentions = contenu.mentions.reduce(CGFloat(0)) { $0 + (CGFloat($1.count) > 140 ? 24 : 12) }
        let pied: CGFloat = 14
            + (contenu.debours.isEmpty ? 0 : 34 + CGFloat(contenu.debours.count) * 31)
            + 24 + CGFloat(contenu.totaux.count) * 16
            + 14 + mentions
            + (contenu.iban.isEmpty ? 0 : 36)
            + (contenu.lienPaiement.isEmpty ? 0 : 76)
            + (contenu.notes.isEmpty ? 0 : 40)
            + (contenu.zoneAcceptation ? 94 : 0)

        var pages: [Range<Int>] = []
        var debut = 0
        var occupe: CGFloat = 0
        for (i, ligne) in contenu.prestations.enumerated() {
            let capacite = pages.isEmpty ? premiere : suivante
            if occupe + hauteur(ligne) > capacite && i > debut {
                pages.append(debut..<i)
                debut = i
                occupe = 0
            }
            occupe += hauteur(ligne)
        }
        pages.append(debut..<contenu.prestations.count)
        // Le pied (débours, totaux, mentions) doit tenir sous les dernières lignes.
        let capaciteDerniere = pages.count == 1 ? premiere : suivante
        if occupe + pied > capaciteDerniere {
            pages.append(contenu.prestations.count..<contenu.prestations.count)
        }
        return pages
    }

    static func pdf(_ contenu: ContenuDocument) -> Data {
        let plages = pagination(contenu)
        let pages = plages.enumerated().map { i, plage in
            AnyView(PageDocumentView(contenu: contenu, lignes: plage, page: i + 1, nombrePages: plages.count))
        }
        return pdf(pages: pages, titre: "\(contenu.titre) \(contenu.numero)", auteur: contenu.emetteur.nom)
    }

    /// Assemble des pages A4 en un PDF.
    static func pdf(pages: [AnyView], titre: String, auteur: String) -> Data {
        let donnees = NSMutableData()
        var cadre = CGRect(origin: .zero, size: taillePage)
        let infos: [CFString: Any] = [
            kCGPDFContextTitle: titre,
            kCGPDFContextAuthor: auteur,
            kCGPDFContextCreator: "FactuMac",
        ]
        guard let consommateur = CGDataConsumer(data: donnees as CFMutableData),
              let ctx = CGContext(consumer: consommateur, mediaBox: &cadre, infos as CFDictionary) else { return Data() }
        for page in pages {
            let vue = page
                .frame(width: taillePage.width, height: taillePage.height)
                .environment(\.colorScheme, .light)
            let rendu = ImageRenderer(content: vue)
            rendu.proposedSize = ProposedViewSize(taillePage)
            rendu.render { _, dessiner in
                ctx.beginPDFPage(nil)
                dessiner(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return donnees as Data
    }
}

/// Une page A4 du document. Couleurs fixes : le rendu ne dépend pas du mode sombre.
struct PageDocumentView: View {
    let contenu: ContenuDocument
    let lignes: Range<Int>
    let page: Int
    let nombrePages: Int

    private let encre = Color.black
    private let gris = Color(white: 0.4)
    private let filet = Color(white: 0.8)
    private let fond = Color(white: 0.95)

    /// Couleur choisie dans « Mon entreprise » pour les titres et les filets ; sinon noir et gris.
    private var accent: Color? { Color(hex: contenu.couleur) }
    private var couleurTitre: Color { accent ?? encre }
    private var couleurIntertitre: Color { accent ?? gris }
    private var couleurFilet: Color { accent?.opacity(0.35) ?? filet }

    /// Barre de séparation pleine, affichée seulement quand une couleur est choisie.
    @ViewBuilder private func barre(_ epaisseur: CGFloat) -> some View {
        if let accent { accent.frame(height: epaisseur) }
    }

    private var estDernierePage: Bool { page == nombrePages }

    /// Logo de l'entreprise à sa taille d'impression (au plus 112 × 56 points).
    private var logo: (image: NSImage, taille: CGSize)? {
        guard let donnees = contenu.logo, let image = NSImage(data: donnees),
              let pixels = LogoEntreprise.dimensions(donnees) else { return nil }
        return (image, LogoEntreprise.tailleAffichage(pixels))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if page == 1 { entete } else { enteteSuite }
            if !lignes.isEmpty || page == 1 { tableau }
            if estDernierePage { pied }
            Spacer(minLength: 0)
            basDePage
        }
        .font(.system(size: 9))
        .foregroundStyle(encre)
        .padding(.horizontal, 42)
        .padding(.vertical, 36)
        .background(Color.white)
        .overlay {
            if contenu.estBrouillon {
                Text("BROUILLON")
                    .font(.system(size: 90, weight: .heavy))
                    .foregroundStyle(Color.red.opacity(0.08))
                    .rotationEffect(.degrees(-35))
            }
        }
    }

    // MARK: En-tête

    private var entete: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if let logo {
                        Image(nsImage: logo.image)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: logo.taille.width, height: logo.taille.height)
                            .padding(.bottom, 6)
                    }
                    Text(contenu.emetteur.nom).font(.system(size: 13, weight: .semibold))
                    if !contenu.emetteur.complementNom.isEmpty { Text(contenu.emetteur.complementNom) }
                    ForEach(contenu.emetteur.adresse, id: \.self) { Text($0) }
                    if !contenu.emetteur.siret.isEmpty {
                        Text("SIRET \(IdentifiantsEntreprise.formaterSIRET(contenu.emetteur.siret))")
                    }
                    if !contenu.emetteur.email.isEmpty { Text(contenu.emetteur.email) }
                    if !contenu.emetteur.telephone.isEmpty { Text(contenu.emetteur.telephone) }
                }
                .foregroundStyle(gris)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(contenu.titre.uppercased()).font(.system(size: 20, weight: .bold))
                        .foregroundStyle(couleurTitre)
                    Text(contenu.estBrouillon ? "Brouillon, sans valeur" : "N° \(contenu.numero)")
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .padding(.bottom, accent == nil ? 0 : 6)
            .overlay(alignment: .bottom) { barre(1.5) }

            HStack(alignment: .top, spacing: 24) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3) {
                    ForEach(contenu.infos, id: \.self) { info in
                        GridRow {
                            Text(info.libelle).foregroundStyle(gris)
                            Text(info.valeur)
                        }
                    }
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text(contenu.zoneAcceptation ? "CLIENT" : "FACTURÉ À").font(.system(size: 8, weight: .semibold)).foregroundStyle(couleurIntertitre)
                    Text(contenu.client.nom).font(.system(size: 11, weight: .semibold))
                    if !contenu.client.complementNom.isEmpty { Text("À l'attention de \(contenu.client.complementNom)") }
                    ForEach(contenu.client.adresse, id: \.self) { Text($0) }
                    if contenu.client.estProfessionnel && !contenu.client.siren.isEmpty {
                        Text("SIREN \(IdentifiantsEntreprise.formaterSIREN(contenu.client.siren))")
                    }
                    if !contenu.client.tvaIntracom.isEmpty { Text("TVA \(contenu.client.tvaIntracom)") }
                }
                .padding(10)
                .frame(width: 220, alignment: .leading)
                .background(fond, in: RoundedRectangle(cornerRadius: 4))
            }

            if !contenu.objet.isEmpty {
                Text("Objet : \(contenu.objet)").font(.system(size: 10, weight: .medium))
            }
        }
    }

    private var enteteSuite: some View {
        HStack {
            Text(contenu.emetteur.nom).foregroundStyle(gris)
            Spacer()
            Text("\(contenu.titre) \(contenu.estBrouillon ? "(brouillon)" : contenu.numero) – suite").font(.system(size: 10, weight: .medium))
                .foregroundStyle(couleurTitre)
        }
        .padding(.bottom, accent == nil ? 0 : 4)
        .overlay(alignment: .bottom) { barre(1.5) }
    }

    // MARK: Lignes

    private var tableau: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Désignation").frame(maxWidth: .infinity, alignment: .leading)
                Text("Qté").frame(width: 50, alignment: .trailing)
                Text("Prix unit. HT").frame(width: 75, alignment: .trailing)
                Text("Montant HT").frame(width: 75, alignment: .trailing)
            }
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(couleurIntertitre)
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(fond)
            .overlay(alignment: .bottom) { barre(1) }

            ForEach(Array(contenu.prestations[lignes].enumerated()), id: \.offset) { _, ligne in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ligne.designation)
                        if !ligne.detail.isEmpty { Text(ligne.detail).font(.system(size: 8)).foregroundStyle(gris) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(ligne.quantite).frame(width: 50, alignment: .trailing)
                    Text(ligne.prixUnitaire).frame(width: 75, alignment: .trailing)
                    Text(ligne.montant).frame(width: 75, alignment: .trailing)
                }
                .monospacedDigit()
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .overlay(alignment: .bottom) { couleurFilet.frame(height: 0.5) }
            }
        }
    }

    // MARK: Pied (dernière page)

    private var pied: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !contenu.debours.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("DÉBOURS (art. 267 II 2° du CGI)")
                        .font(.system(size: 8, weight: .semibold)).foregroundStyle(couleurIntertitre)
                        .padding(.vertical, 5).padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(fond)
                        .overlay(alignment: .bottom) { barre(1) }
                    ForEach(Array(contenu.debours.enumerated()), id: \.offset) { _, ligne in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ligne.designation)
                                if !ligne.detail.isEmpty { Text(ligne.detail).font(.system(size: 8)).foregroundStyle(gris) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(ligne.montant).frame(width: 75, alignment: .trailing)
                        }
                        .monospacedDigit()
                        .padding(.vertical, 4).padding(.horizontal, 6)
                        .overlay(alignment: .bottom) { couleurFilet.frame(height: 0.5) }
                    }
                }
            }

            HStack {
                Spacer()
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 4) {
                    ForEach(contenu.totaux, id: \.self) { total in
                        GridRow {
                            Text(total.libelle).gridColumnAlignment(.leading)
                            Text(total.montant).monospacedDigit()
                        }
                        .font(.system(size: total.emphase ? 11 : 9, weight: total.emphase ? .bold : .regular))
                    }
                }
                .padding(10)
                .background(fond, in: RoundedRectangle(cornerRadius: 4))
            }

            VStack(alignment: .leading, spacing: 3) {
                ForEach(contenu.mentions, id: \.self) { Text($0) }
            }
            .font(.system(size: 8))
            .foregroundStyle(gris)

            if !contenu.iban.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Coordonnées bancaires").font(.system(size: 8, weight: .semibold)).foregroundStyle(couleurTitre)
                    Text("IBAN \(contenu.iban)\(contenu.bic.isEmpty ? "" : "  ·  BIC \(contenu.bic)")").monospaced()
                }
                .font(.system(size: 8))
            }

            if !contenu.lienPaiement.isEmpty {
                HStack(alignment: .center, spacing: 10) {
                    if let qr = CodeQR.image(contenu.lienPaiement) {
                        Image(nsImage: qr)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: 62, height: 62)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Payer par carte bancaire")
                            .font(.system(size: 8, weight: .semibold)).foregroundStyle(couleurTitre)
                        Text("Scannez le code ou ouvrez le lien ci-dessous : paiement sécurisé par Stripe.")
                        Text(contenu.lienPaiement).monospaced()
                        if contenu.lienPaiementTest {
                            Text("Lien de test : aucun paiement réel ne sera débité.").foregroundStyle(Color.red)
                        }
                    }
                }
                .font(.system(size: 8))
            }

            if !contenu.notes.isEmpty {
                Text(contenu.notes).font(.system(size: 8))
            }

            if contenu.zoneAcceptation {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bon pour accord").font(.system(size: 10, weight: .semibold)).foregroundStyle(couleurTitre)
                    Text("Date, nom et signature du client, précédés de la mention « Bon pour accord »").font(.system(size: 8)).foregroundStyle(gris)
                }
                .padding(10)
                .frame(width: 260, height: 80, alignment: .topLeading)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(accent ?? filet))
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var basDePage: some View {
        HStack {
            Text([contenu.emetteur.nom,
                  contenu.emetteur.siret.isEmpty ? "" : "SIRET \(IdentifiantsEntreprise.formaterSIRET(contenu.emetteur.siret))",
                  contenu.emetteur.codeAPE.isEmpty ? "" : "APE \(contenu.emetteur.codeAPE)"]
                .filter { !$0.isEmpty }.joined(separator: " · "))
            Spacer()
            Text("Page \(page) / \(nombrePages)")
        }
        .font(.system(size: 7))
        .foregroundStyle(gris)
    }
}

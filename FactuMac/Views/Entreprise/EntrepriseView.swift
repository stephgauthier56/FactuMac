import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Réglages de l'entreprise : identité, coordonnées, banque et mentions légales.
struct EntrepriseView: View {
    @Environment(\.modelContext) private var contexte
    @Query private var entreprises: [Entreprise]

    var body: some View {
        Group {
            if let entreprise = entreprises.first {
                EntrepriseFormulaire(entreprise: entreprise)
            } else {
                ProgressView()
                    .onAppear { contexte.insert(Entreprise()) }
            }
        }
        .navigationTitle("Mon entreprise")
    }
}

private struct EntrepriseFormulaire: View {
    @Bindable var entreprise: Entreprise
    @Environment(\.rechercheEntreprises) private var service

    @State private var chargement = false
    @State private var message: String?
    @State private var choixLogo = false
    @State private var erreurLogo: String?

    var body: some View {
        Form {
            Section("Identité") {
                TextField("Prénom et nom", text: $entreprise.nom)
                if !entreprise.denominationLegale.isEmpty {
                    LabeledContent("Sur vos documents", value: entreprise.denominationLegale)
                }
                TextField("Nom commercial (facultatif)", text: $entreprise.nomCommercial)
                LabeledContent("SIRET") {
                    HStack {
                        TextField("SIRET", text: $entreprise.siret, prompt: Text("14 chiffres"))
                            .labelsHidden()
                            .monospacedDigit()
                        if chargement { ProgressView().controlSize(.small) }
                        Button("Compléter") { Task { await completer() } }
                            .disabled(!IdentifiantsEntreprise.estSIRETValide(entreprise.siret) || chargement)
                            .help("Remplit l'adresse et le code APE depuis l'annuaire des entreprises")
                    }
                }
                if !entreprise.siret.isEmpty && !IdentifiantsEntreprise.estSIRETValide(entreprise.siret) {
                    Text("Ce SIRET n'est pas valide.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                TextField("Code APE", text: $entreprise.codeAPE)
                Picker("Déclaration URSSAF", selection: $entreprise.periodiciteURSSAF) {
                    ForEach(PeriodiciteURSSAF.allCases) { Text($0.libelle).tag($0) }
                }
            }

            Section {
                Picker("Activité principale", selection: $entreprise.activite) {
                    ForEach(CategorieActivite.allCases) { Text($0.libelle).tag($0) }
                }
                Toggle("J'exerce aussi une activité d'une autre catégorie", isOn: $entreprise.activiteMixte)
                if entreprise.peutEtreBIC {
                    Picker("Statut pour le BIC", selection: $entreprise.estArtisan) {
                        Text("Commerçant (CCI)").tag(false)
                        Text("Artisan (CMA)").tag(true)
                    }
                }
            } header: {
                Text("Régime micro-entreprise")
            } footer: {
                Text(entreprise.activiteMixte
                     ? "La catégorie se choisit sur chaque article et chaque ligne ; à défaut, c'est l'activité principale. Un changement ne modifie pas les factures déjà émises."
                     : "Elle décide des taux URSSAF, des seuils et de la case de la déclaration de revenus. Votre catégorie figure sur votre espace URSSAF. Un changement ne modifie pas les factures déjà émises.")
            }

            Section("Coordonnées") {
                TextField("Adresse", text: $entreprise.adresse)
                TextField("Complément", text: $entreprise.complementAdresse)
                TextField("Code postal", text: $entreprise.codePostal)
                TextField("Ville", text: $entreprise.ville)
                TextField("E-mail", text: $entreprise.email)
                TextField("Téléphone", text: $entreprise.telephone)
                TextField("Site web", text: $entreprise.siteWeb)
            }

            Section {
                TextField("IBAN", text: $entreprise.iban)
                    .monospaced()
                TextField("BIC", text: $entreprise.bic)
                    .monospaced()
            } header: {
                Text("Banque")
            } footer: {
                Text("Affichés sur les factures pour le paiement par virement.")
            }

            SectionStripe()

            SectionSuperPDP(entreprise: entreprise)

            Section {
                TextField("Mention TVA", text: Binding(get: { entreprise.mentionTVA.isEmpty ? "" : entreprise.mentionTVA(le: Date()) },
                                                         set: { entreprise.mentionTVA = $0 }))
                Stepper(value: $entreprise.delaiPaiementJours, in: 0...60, step: 5) {
                    LabeledContent("Délai de paiement", value: entreprise.delaiPaiementJours == 0
                        ? "À réception"
                        : "\(entreprise.delaiPaiementJours) jours")
                }
                TextField("Pénalités de retard", text: $entreprise.mentionPenalites, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Mentions sur les factures")
            } footer: {
                Text("La mention de TVA suit la loi : art. 293 B du CGI jusqu'au 31 décembre 2026, art. L. 233-3 du CIBS ensuite. Un texte personnalisé n'est jamais remplacé. Entre professionnels, le délai de paiement ne peut pas dépasser 60 jours.")
            }

            SectionRappels(entreprise: entreprise)

            Section("Devis") {
                Stepper(value: $entreprise.validiteDevisJours, in: 15...180, step: 15) {
                    LabeledContent("Validité des devis", value: "\(entreprise.validiteDevisJours) jours")
                }
                Stepper(value: $entreprise.pourcentageAcompteDefaut, in: 0...100, step: 5) {
                    LabeledContent("Acompte proposé", value: entreprise.pourcentageAcompteDefaut == 0
                        ? "Aucun" : "\(entreprise.pourcentageAcompteDefaut) %")
                }
            }

            Section {
                LabeledContent("Logo") {
                    HStack(spacing: 12) {
                        if let donnees = entreprise.logo, let image = NSImage(data: donnees) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 112, maxHeight: 56)
                                .padding(4)
                                .background(.white, in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                                .help(LogoEntreprise.dimensions(donnees).map { "\(Int($0.width)) × \(Int($0.height)) pixels" } ?? "")
                        }
                        Button(entreprise.logo == nil ? "Choisir une image…" : "Remplacer…") { choixLogo = true }
                        if entreprise.logo != nil {
                            Button("Retirer", role: .destructive) { entreprise.logo = nil }
                        }
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first, let donnees = try? Data(contentsOf: url) else { return false }
                    importerLogo(donnees)
                    return true
                }
                LabeledContent("Couleur des titres et filets") {
                    HStack {
                        ColorPicker("Couleur des titres et filets", selection: couleurDocuments, supportsOpacity: false)
                            .labelsHidden()
                        Button("Noir et gris") { entreprise.couleurDocuments = "" }
                            .disabled(entreprise.couleurDocuments.isEmpty)
                    }
                }
            } header: {
                Text("Apparence des documents")
            } footer: {
                Text("Logo carré (500 × 500 pixels) ou long (1000 × 500), en PNG ou JPEG ; il s'affiche en haut à gauche des devis, factures, acomptes et avoirs. La couleur et le logo s'appliquent aux aperçus et aux documents émis ensuite ; les PDF déjà émis restent inchangés.")
            }

            if let message {
                Section {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choixLogo, allowedContentTypes: [.image]) { resultat in
            guard case .success(let url) = resultat else { return }
            let acces = url.startAccessingSecurityScopedResource()
            defer { if acces { url.stopAccessingSecurityScopedResource() } }
            do {
                importerLogo(try Data(contentsOf: url))
            } catch {
                erreurLogo = error.localizedDescription
            }
        }
        .alert("Logo non importé", isPresented: Binding(get: { erreurLogo != nil }, set: { if !$0 { erreurLogo = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreurLogo ?? "")
        }
    }

    private func importerLogo(_ donnees: Data) {
        do {
            entreprise.logo = try LogoEntreprise.preparer(donnees)
        } catch {
            erreurLogo = error.localizedDescription
        }
    }

    /// Lien entre le panneau de couleurs de macOS et la couleur enregistrée (texte hexadécimal).
    private var couleurDocuments: Binding<Color> {
        Binding(
            get: { Color(hex: entreprise.couleurDocuments) ?? .black },
            set: { entreprise.couleurDocuments = $0.hex }
        )
    }

    private func completer() async {
        chargement = true
        message = nil
        defer { chargement = false }
        do {
            guard let trouvee = try await service.rechercher(entreprise.siret).first else {
                message = "Aucune entreprise trouvée pour ce SIRET."
                return
            }
            if entreprise.nom.isEmpty { entreprise.nom = trouvee.nom.capitalized }
            entreprise.siret = trouvee.siret
            entreprise.adresse = trouvee.adresse
            entreprise.codePostal = trouvee.codePostal
            entreprise.ville = trouvee.ville
            entreprise.codeAPE = trouvee.codeNAF
            message = "Coordonnées complétées depuis l'annuaire des entreprises."
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Réglage du paiement par carte : clé Stripe restreinte, rangée dans le trousseau pour cette base.
private struct SectionStripe: View {
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(GestionBases.self) private var bases
    @State private var saisie = ""
    @State private var enCours = false
    @State private var message: String?
    @State private var erreur: String?

    var body: some View {
        Section {
            if let stripe {
                if let c = stripe.configuration {
                    LabeledContent("Clé enregistrée") {
                        HStack(spacing: 6) {
                            if c.estTest {
                                Text("MODE TEST").font(.caption2.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 4).background(.orange, in: RoundedRectangle(cornerRadius: 3))
                            }
                            Text(c.apercu).monospaced()
                        }
                    }
                    HStack {
                        Button("Tester la connexion") { tester(c.cle) }
                        Button("Retirer la clé", role: .destructive) {
                            stripe.retirer()
                            message = nil
                        }
                    }
                } else {
                    SecureField("Clé restreinte Stripe", text: $saisie, prompt: Text(bases.courante.estDemo ? "rk_test_…" : "rk_test_… ou rk_live_…"))
                    Button("Enregistrer et tester") { tester(saisie) }
                        .disabled(saisie.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if enCours { ProgressView().controlSize(.small) }
                if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
                if let erreur { Label(erreur, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
        } header: {
            Text("Paiement par carte (Stripe)")
        } footer: {
            Text("Avec une clé, chaque facture émise porte un lien de paiement par carte et son QR code, repris dans l'e-mail ; les paiements reçus sont pointés automatiquement. Créez dans Stripe une clé restreinte : Payment Links, Produits et Prix en écriture, Checkout Sessions en lecture. Elle est rangée dans le trousseau du Mac, pour cette base seulement. Frais Stripe : 1,5 % + 0,25 € par paiement par carte européenne.")
        }
        .disabled(enCours)
    }

    private func tester(_ cle: String) {
        guard let stripe else { return }
        enCours = true
        message = nil
        erreur = nil
        Task {
            defer { enCours = false }
            do {
                try await stripe.enregistrer(cle)
                saisie = ""
                message = "Stripe a accepté la clé."
            } catch {
                erreur = error.localizedDescription
            }
        }
    }
}

/// Réglage de la facture électronique : application Super PDP de l'utilisateur, coût, dernière synchronisation.
private struct SectionSuperPDP: View {
    @Bindable var entreprise: Entreprise
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?
    @Environment(GestionBases.self) private var bases
    @Environment(\.modelContext) private var contexte
    @Query(filter: #Predicate<Facture> { $0.estEmise }) private var factures: [Facture]
    @State private var clientID = ""
    @State private var secret = ""
    @State private var enCours = false
    @State private var message: String?
    @State private var erreur: String?

    /// Factures émises sur les douze derniers mois qui seraient transmises (base de l'estimation).
    private var facturesParAn: Int {
        let debut = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
        return factures.filter { $0.dateEmission >= debut && Transmission.concernee($0) }.count
    }

    var body: some View {
        Section {
            if let superpdp {
                if let c = superpdp.configuration {
                    LabeledContent("Application") {
                        HStack(spacing: 6) {
                            if c.bacASable {
                                Text("BAC À SABLE").font(.caption2.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 4).background(.orange, in: RoundedRectangle(cornerRadius: 3))
                            }
                            Text(c.apercu).monospaced()
                        }
                    }
                    LabeledContent("Entreprise chez Super PDP", value: c.entreprise)
                    LabeledContent("Mon adresse de facturation") {
                        TextField("Adresse", text: $entreprise.adresseFacturation, prompt: Text("SIREN par défaut"))
                            .labelsHidden().monospaced()
                    }
                    if let d = superpdp.derniereSynchronisation {
                        LabeledContent("Dernière synchronisation", value: d.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let r = superpdp.dernierRapport, let e = r.erreur {
                        Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    HStack {
                        Button("Synchroniser maintenant") {
                            agir { _ = await superpdp.synchroniser(contexte: contexte) }
                        }
                        .disabled(superpdp.synchronisationEnCours)
                        Button("Retirer l'application", role: .destructive) {
                            superpdp.retirer()
                            message = nil
                        }
                    }
                } else {
                    TextField("Identifiant client (client_id)", text: $clientID)
                        .monospaced()
                    SecureField("Secret (client_secret)", text: $secret)
                    Button("Enregistrer et tester") { enregistrer() }
                        .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty || secret.isEmpty)
                }
                if enCours || superpdp.synchronisationEnCours { ProgressView().controlSize(.small) }
                if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
                if let erreur { Label(erreur, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                LabeledContent("Coût estimé") {
                    Text(Self.estimation(facturesParAn))
                }
            }
        } header: {
            Text("Facture électronique (Super PDP)")
        } footer: {
            Text(bases.courante.estDemo
                ? "Base de démonstration : seule une application du bac à sable Super PDP est acceptée, aucune vraie facture ne part."
                : "Les factures émises à des entreprises françaises sont déposées automatiquement chez Super PDP, qui les transmet à la plateforme du client ; leurs statuts et vos encaissements sont suivis, et les factures de vos fournisseurs arrivent dans Achats. Super PDP facture l'accès par API 0,01 € HT par facture, avec un minimum de 10 € HT par an. Les identifiants sont rangés dans le trousseau du Mac, pour cette base seulement.")
        }
        .disabled(enCours)
    }

    /// « 24 factures par an : 10 € HT (minimum annuel) ».
    static func estimation(_ nombre: Int) -> String {
        let cout = max(Decimal(10), Decimal(nombre) / 100)
        let pluriel = nombre > 1 ? "factures" : "facture"
        let minimum = Decimal(nombre) / 100 < 10 ? " (minimum annuel)" : ""
        return "\(nombre) \(pluriel) sur 12 mois : \(Montant.texte(cout)) HT par an\(minimum)"
    }

    private func enregistrer() {
        guard let superpdp else { return }
        agir {
            do {
                try await superpdp.enregistrer(clientID: clientID, secret: secret, entreprise: entreprise)
                clientID = ""
                secret = ""
                message = "Super PDP a accepté l'application."
                await superpdp.synchroniser(contexte: contexte)
            } catch {
                erreur = error.localizedDescription
            }
        }
    }

    private func agir(_ action: @escaping () async -> Void) {
        enCours = true
        message = nil
        erreur = nil
        Task {
            defer { enCours = false }
            await action()
        }
    }
}

#Preview {
    EntrepriseView()
        .environment(try! GestionBases(dossier: .temporaryDirectory.appending(path: "apercu")))
        .modelContainer(for: SchemaFactuMac.modeles, inMemory: true)
}

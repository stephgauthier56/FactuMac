import SwiftUI
import SwiftData

struct FactureDetailView: View {
    @Bindable var facture: Facture

    var body: some View {
        if facture.estEmise {
            FactureEmise(facture: facture)
        } else {
            FactureEditeur(facture: facture)
        }
    }
}

// MARK: - Brouillon

private struct FactureEditeur: View {
    @Bindable var facture: Facture
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?

    @State private var apercu: Data?
    @State private var erreur: AlerteErreur?
    @State private var confirmation = false
    @State private var emissionEnCours = false

    private var periode: Binding<Bool> {
        Binding(get: { facture.finPrestation != nil },
                set: { facture.finPrestation = $0 ? facture.debutPrestation : nil })
    }

    var body: some View {
        Form {
            Section {
                ChoixClient(client: $facture.client, desactive: facture.devis != nil || facture.type == .avoir)
                TextField("Objet", text: $facture.objet)
                if let devis = facture.devis {
                    LabeledContent("Devis") {
                        Button(devis.numero ?? "Brouillon") { navigation.ouvrir(devis) }
                            .buttonStyle(.link)
                    }
                }
                if let r = facture.recurrence {
                    LabeledContent("Préparée par") {
                        Button("Facture récurrente") { navigation.ouvrir(r) }
                            .buttonStyle(.link)
                    }
                }
                if facture.type == .avoir {
                    LabeledContent("Facture corrigée", value: facture.referenceOrigine)
                }
            } header: {
                Text(facture.type.libelle)
            }

            Section("Dates") {
                DatePicker(facture.type == .acompte ? "Date de la commande" : "Date de la prestation",
                           selection: $facture.debutPrestation, displayedComponents: .date)
                if facture.type != .acompte {
                    Toggle("Prestation sur une période", isOn: periode)
                    if let fin = facture.finPrestation {
                        DatePicker("Fin de la prestation", selection: Binding(get: { fin }, set: { facture.finPrestation = $0 }),
                                   in: facture.debutPrestation..., displayedComponents: .date)
                    }
                }
                if facture.type != .avoir {
                    Stepper(value: $facture.delaiPaiementJours, in: 0...60, step: 5) {
                        LabeledContent("Délai de paiement", value: facture.delaiPaiementJours == 0
                            ? "À réception" : "\(facture.delaiPaiementJours) jours")
                    }
                }
                LabeledContent("Date d'émission", value: "Le jour de l'émission")
                    .foregroundStyle(.secondary)
            }

            if facture.type != .avoir, let stripe, let configuration = stripe.configuration {
                Section {
                    Toggle("Proposer le paiement par carte", isOn: $facture.proposerPaiementCarte)
                } footer: {
                    Text(configuration.estTest
                         ? "Un lien Stripe de test et son QR code seront imprimés sur la facture : aucun paiement réel."
                         : "Un lien Stripe et son QR code seront imprimés sur la facture. Le paiement sera pointé automatiquement.")
                }
            }

            Section("Références (facultatif)") {
                TextField("N° de bon de commande du client", text: $facture.numeroBonCommande)
                TextField("Lieu d'exécution, s'il diffère de l'adresse du client", text: $facture.adresseExecution)
            }

            LignesEditeur(lignes: facture.lignesOrdonnees, client: facture.client,
                          ajouter: { facture.ajouterLigne($0) },
                          supprimer: { facture.supprimer($0, contexte: contexte) },
                          deplacer: { facture.deplacer($0, de: $1) })

            TotauxSection(totaux: facture.totaux, acomptes: facture.acomptesDeduits,
                          libelleNet: facture.type == .avoir ? "Montant de l'avoir" : facture.type == .solde ? "Reste à payer" : "Net à payer")

            Section("Notes imprimées sur la facture") {
                TextField("Notes", text: $facture.notes, axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...6)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("\(facture.type.libelle) (brouillon)")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    apercu = RenduPDF.pdf(ContenuDocument(facture: facture, entreprise: .courante(contexte)))
                } label: {
                    Label("Aperçu", systemImage: "eye")
                }
                Button {
                    let p = Validation.problemes(facture: facture, entreprise: .courante(contexte))
                    if p.isEmpty { confirmation = true } else { erreur = AlerteErreur(message: ErreurEmission.incomplet(p).localizedDescription) }
                } label: {
                    Label("Émettre", systemImage: "checkmark.seal")
                }
                .disabled(emissionEnCours)
            }
        }
        .confirmationDialog("Émettre \(facture.type == .avoir ? "cet avoir" : "cette facture") ?", isPresented: $confirmation, titleVisibility: .visible) {
            Button("Émettre") { emettre() }
        } message: {
            Text("Un numéro définitif lui sera attribué. Elle ne pourra plus être modifiée ni supprimée : une erreur se corrigera par un avoir.")
        }
        .sheet(item: Binding(get: { apercu.map { DonneesApercu(donnees: $0) } }, set: { apercu = $0?.donnees })) {
            FeuilleApercu(donnees: $0.donnees, nomFichier: ContenuDocument(facture: facture, entreprise: .courante(contexte)).nomFichier)
        }
        .alert("Impossible d'émettre", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }
}

extension FactureEditeur {
    private func emettre() {
        guard !emissionEnCours else { return }
        emissionEnCours = true
        Task {
            defer { emissionEnCours = false }
            do {
                try await EmissionFacture.emettre(facture, contexte: contexte, stripe: stripe, superpdp: superpdp)
            } catch {
                erreur = AlerteErreur(message: error.localizedDescription)
            }
        }
    }
}

// MARK: - Facture émise (lecture seule)

private struct FactureEmise: View {
    let facture: Facture
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?
    @State private var export = false
    @State private var saisie = false
    @State private var aAnnuler: Paiement?
    @State private var erreur: AlerteErreur?

    var body: some View {
        HSplitView {
            Group {
                if let pdf = facture.pdf {
                    ApercuPDF(donnees: pdf)
                } else {
                    ContentUnavailableView("PDF indisponible", systemImage: "doc")
                }
            }
            .frame(minWidth: 370)

            Form {
                Section(facture.type.libelle) {
                    LabeledContent("Numéro", value: facture.numero ?? "")
                    LabeledContent("Émise le", value: facture.dateEmission.formatted(date: .long, time: .omitted))
                    if facture.type != .avoir {
                        LabeledContent("Échéance", value: facture.dateEcheance.formatted(date: .long, time: .omitted))
                    }
                    LabeledContent("Client", value: facture.nomClient)
                    LabeledContent("Chiffre d'affaires", value: Montant.texte(facture.totaux.prestations))
                    if facture.totaux.debours != 0 {
                        LabeledContent("Débours (hors CA)", value: Montant.texte(facture.totaux.debours))
                    }
                    LabeledContent(facture.type == .avoir ? "Montant de l'avoir" : "Net à payer") {
                        Text(Montant.texte(facture.totaux.netAPayer)).bold()
                    }
                    LabeledContent("Format") {
                        if FacturX.estFacturX(facture.pdf) {
                            Label("Factur-X", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                                .help("PDF/A-3 avec les données structurées de la facture (profil EN 16931)")
                        } else if facture.pdf != nil {
                            Button("Ajouter les données Factur-X") {
                                do { try ConversionFacturX.convertir(facture, entreprise: .courante(contexte), contexte: contexte) }
                                catch { erreur = AlerteErreur(message: error.localizedDescription) }
                            }
                            .help("Joint le fichier factur-x.xml au PDF archivé, sans changer son contenu visible")
                        }
                    }
                }
                .monospacedDigit()

                Section {
                    if facture.type != .avoir {
                        LabeledContent("Statut") { BadgeReglement(statut: facture.statutReglement()) }
                        if facture.montantAvoirs > 0 {
                            LabeledContent("Avoirs", value: "− " + Montant.texte(facture.montantAvoirs))
                        }
                        LabeledContent("Reste dû", value: Montant.texte(facture.resteDu))
                    }
                    ForEach(facture.paiements.sorted { ($0.date, $0.dateSaisie) < ($1.date, $1.dateSaisie) }) { p in
                        LignePaiement(paiement: p)
                            .contextMenu {
                                if !p.estAnnule && !p.estAnnulation {
                                    Button("Annuler cet encaissement…") { aAnnuler = p }
                                }
                            }
                    }
                    if facture.type == .avoir || facture.resteDu > 0 {
                        Button(facture.type == .avoir ? "Enregistrer un remboursement…" : "Enregistrer un paiement…") { saisie = true }
                    }
                } header: {
                    Text(facture.type == .avoir ? "Remboursements" : "Paiements")
                } footer: {
                    if !facture.paiements.isEmpty {
                        Text("Clic droit sur un encaissement pour l'annuler : une écriture inverse est ajoutée au livre de recettes.")
                    }
                }
                .monospacedDigit()

                if facture.type != .avoir && (facture.statutReglement() == .enRetard || !facture.relances.isEmpty) {
                    SectionRelances(facture: facture, erreur: $erreur)
                }

                if facture.type != .avoir && (stripe?.estConfigure == true || !facture.lienPaiementURL.isEmpty) {
                    SectionPaiementCarte(facture: facture, erreur: $erreur)
                }

                if superpdp?.estConfigure == true || facture.transmission != .nonConcernee {
                    SectionTransmission(facture: facture)
                }

                if let devis = facture.devis {
                    Section("Devis") {
                        Button("Ouvrir le devis \(devis.numero ?? "")") { navigation.ouvrir(devis) }
                    }
                }

                Section {
                    Button("Envoyer par e-mail…") {
                        do { try EnvoiCourriel.envoyer(facture: facture, entreprise: .courante(contexte)) }
                        catch { erreur = AlerteErreur(message: error.localizedDescription) }
                    }
                    .disabled(facture.pdf == nil)
                    .help("Ouvre Mail avec le PDF en pièce jointe")
                    Button("Enregistrer le PDF…") { export = true }.disabled(facture.pdf == nil)
                    if facture.type != .avoir {
                        Button("Créer un avoir") {
                            navigation.factureOuverte = Conversion.avoir(depuis: facture, contexte: contexte)
                        }
                    }
                    Button("Dupliquer en nouvelle facture") {
                        navigation.factureOuverte = Conversion.dupliquer(facture, contexte: contexte)
                    }
                    if facture.type == .standard {
                        Button("Rendre récurrente…") { navigation.ouvrir(Recurrences.depuis(facture, contexte: contexte)) }
                            .help("Prépare le même brouillon tous les mois, tous les ans…")
                    }
                } footer: {
                    Text("Une facture émise ne se modifie pas. Pour corriger une erreur, créez un avoir puis une nouvelle facture.")
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
        }
        .navigationTitle("\(facture.type.libelle) \(facture.numero ?? "")")
        .fileExporter(isPresented: $export, document: FichierPDF(donnees: facture.pdf ?? Data()), contentType: .pdf,
                      defaultFilename: ContenuDocument(facture: facture, entreprise: .courante(contexte)).nomFichier) { _ in }
        .sheet(isPresented: $saisie) { SaisiePaiementView(facture: facture) }
        .alert("Action impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
        .confirmationDialog("Annuler cet encaissement ?", isPresented: Binding(
            get: { aAnnuler != nil }, set: { if !$0 { aAnnuler = nil } }
        ), titleVisibility: .visible) {
            Button("Ajouter l'écriture d'annulation", role: .destructive) {
                if let p = aAnnuler {
                    do { try Encaissement.annuler(p, contexte: contexte) }
                    catch { erreur = AlerteErreur(message: error.localizedDescription) }
                }
                aAnnuler = nil
            }
        } message: {
            Text("L'encaissement reste au livre de recettes ; une écriture de même montant, en négatif, datée d'aujourd'hui, l'annule.")
        }
    }
}

// MARK: - Relances

private struct SectionRelances: View {
    let facture: Facture
    @Binding var erreur: AlerteErreur?
    @Environment(\.modelContext) private var contexte
    @Query private var entreprises: [Entreprise]

    var body: some View {
        let relances = facture.relances
        Section {
            ForEach(Array(relances.enumerated()), id: \.offset) { i, date in
                LabeledContent("Relance \(i + 1)", value: date.formatted(date: .long, time: .omitted))
            }
            if let prochaine = facture.prochaineRelance(ReglesRelance(entreprises.first)) {
                LabeledContent("Prochaine relance", value: prochaine <= Date() ? "À faire" : prochaine.formatted(date: .long, time: .omitted))
                Button("Relancer par e-mail…") {
                    do { try EnvoiCourriel.relancer(facture: facture, entreprise: .courante(contexte)) }
                    catch { erreur = AlerteErreur(message: error.localizedDescription) }
                }
                .disabled(facture.pdf == nil)
                Button("Noter une relance faite autrement") { noter(relances + [Date()]) }
                    .help("Par téléphone ou par courrier, par exemple")
            }
            if !relances.isEmpty {
                Button("Retirer la dernière relance") { noter(relances.dropLast()) }
                    .help("Si l'e-mail n'a finalement pas été envoyé")
            }
        } header: {
            Text("Relances")
        } footer: {
            Text("La relance est notée dès que l'e-mail s'ouvre dans Mail. Le rythme se règle dans Mon entreprise.")
        }
    }

    private func noter(_ dates: [Date]) {
        facture.relances = dates
        do { try contexte.save() } catch { erreur = AlerteErreur(message: error.localizedDescription) }
    }
}

// MARK: - Facture électronique (Super PDP)

private struct SectionTransmission: View {
    let facture: Facture
    @Environment(\.modelContext) private var contexte
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?

    var body: some View {
        Section {
            LabeledContent("État") {
                Text(facture.transmission.libelle)
                    .foregroundStyle(couleur)
            }
            if !facture.transmissionStatut.isEmpty && facture.transmission != .rejetee {
                LabeledContent("Dernier statut", value: Transmission.libelle(facture.transmissionStatut))
            }
            if !facture.transmissionMessage.isEmpty {
                Text(facture.transmissionMessage).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let d = facture.transmissionDate {
                LabeledContent("Déposée le", value: d.formatted(date: .abbreviated, time: .shortened))
            }
            if facture.encaissementDeclare > 0 {
                LabeledContent("Encaissement déclaré", value: Montant.texte(facture.encaissementDeclare))
            }
            if let superpdp, superpdp.estConfigure {
                switch facture.transmission {
                case .nonConcernee, .rejetee:
                    if Transmission.concernee(facture) {
                        Button(facture.transmission == .rejetee ? "Renvoyer à Super PDP" : "Transmettre à Super PDP") {
                            Transmission.mettreEnFile(facture)
                            try? contexte.save()
                            Task { await superpdp.synchroniser(contexte: contexte) }
                        }
                    }
                case .aTransmettre, .deposee:
                    Button("Actualiser le statut") { Task { await superpdp.synchroniser(contexte: contexte) } }
                }
                if superpdp.synchronisationEnCours { ProgressView().controlSize(.small) }
            }
        } header: {
            Text("Facture électronique")
        } footer: {
            if !Transmission.concernee(facture) && facture.transmission == .nonConcernee {
                Text("Seules les factures à des entreprises établies en France passent par la plateforme agréée.")
            }
        }
    }

    private var couleur: Color {
        switch facture.transmission {
        case .deposee: facture.transmissionStatut == "fr:210" || facture.transmissionStatut == "fr:207" ? .orange : .green
        case .rejetee: .red
        case .aTransmettre: .orange
        case .nonConcernee: .secondary
        }
    }
}

// MARK: - Paiement par carte (lien Stripe)

private struct SectionPaiementCarte: View {
    let facture: Facture
    @Binding var erreur: AlerteErreur?
    @Environment(\.modelContext) private var contexte
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @State private var enCours = false

    var body: some View {
        Section {
            if !facture.lienPaiementURL.isEmpty {
                LabeledContent("Lien") {
                    HStack(spacing: 6) {
                        if facture.lienPaiementTest {
                            Text("TEST").font(.caption2.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 4).background(.orange, in: RoundedRectangle(cornerRadius: 3))
                        }
                        Text(facture.lienPaiementActif ? "Actif" : "Désactivé")
                            .foregroundStyle(facture.lienPaiementActif ? .green : .secondary)
                    }
                }
                if facture.lienPaiementActif {
                    LabeledContent("Montant demandé", value: Montant.texte(facture.lienPaiementMontant))
                    HStack {
                        Button("Copier le lien") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(facture.lienPaiementURL, forType: .string)
                        }
                        if let url = URL(string: facture.lienPaiementURL) {
                            Link("Ouvrir", destination: url)
                        }
                    }
                }
            }
            if let stripe, stripe.estConfigure {
                if facture.lienPaiementActif {
                    Button("Vérifier les paiements par carte") { agir { await verifier(stripe) } }
                    Button("Désactiver le lien", role: .destructive) {
                        agir {
                            guard let c = stripe.configuration else { return }
                            try await PaiementEnLigne.desactiver(facture, contexte: contexte, configuration: c, service: stripe.service)
                        }
                    }
                } else if facture.estAEncaisser && facture.resteDu >= PaiementEnLigne.montantMinimum {
                    Button("Créer un lien de paiement (\(Montant.texte(facture.resteDu)))") {
                        agir {
                            guard let c = stripe.configuration else { return }
                            try await PaiementEnLigne.creerLien(facture, contexte: contexte, configuration: c, service: stripe.service)
                        }
                    }
                }
            }
            if enCours { ProgressView().controlSize(.small) }
        } header: {
            Text("Paiement par carte")
        } footer: {
            if facture.lienPaiementActif {
                Text("Le lien figure dans l'e-mail d'envoi et de relance. Les paiements reçus sont pointés automatiquement à l'ouverture de FactuMac.")
            } else if !facture.lienPaiementURL.isEmpty {
                Text("Le lien est désactivé : la facture est réglée, ou son montant a changé (avoir, autre paiement).")
            } else {
                Text("Un lien créé maintenant n'apparaît pas sur le PDF déjà émis, mais il est ajouté aux e-mails.")
            }
        }
        .disabled(enCours)
        .onChange(of: facture.paiements.count) {
            // Paiement saisi à la main : le lien ne demande peut-être plus le bon montant.
            guard let stripe, facture.lienPaiementActif else { return }
            Task { await verifier(stripe) }
        }
    }

    private func verifier(_ stripe: EtatStripe) async {
        await stripe.synchroniser([facture], contexte: contexte)
    }

    private func agir(_ action: @escaping () async throws -> Void) {
        enCours = true
        Task {
            defer { enCours = false }
            do { try await action() } catch { erreur = AlerteErreur(message: error.localizedDescription) }
        }
    }
}

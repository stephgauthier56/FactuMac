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

    @State private var apercu: Data?
    @State private var erreur: AlerteErreur?
    @State private var confirmation = false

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
            }
        }
        .confirmationDialog("Émettre \(facture.type == .avoir ? "cet avoir" : "cette facture") ?", isPresented: $confirmation, titleVisibility: .visible) {
            Button("Émettre") {
                do {
                    try Emission.emettre(facture, entreprise: .courante(contexte), contexte: contexte)
                } catch {
                    erreur = AlerteErreur(message: error.localizedDescription)
                }
            }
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

// MARK: - Facture émise (lecture seule)

private struct FactureEmise: View {
    let facture: Facture
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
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
                    LabeledContent("Prestations (CA)", value: Montant.texte(facture.totaux.prestations))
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

import SwiftUI
import SwiftData

struct DevisDetailView: View {
    @Bindable var devis: Devis

    var body: some View {
        if devis.statut == .brouillon {
            DevisEditeur(devis: devis)
        } else {
            DevisFige(devis: devis)
        }
    }
}

// MARK: - Brouillon

private struct DevisEditeur: View {
    @Bindable var devis: Devis
    @Environment(\.modelContext) private var contexte

    @State private var apercu: Data?
    @State private var erreur: AlerteErreur?

    var body: some View {
        Form {
            Section("Client et objet") {
                ChoixClient(client: $devis.client)
                TextField("Objet", text: $devis.objet, prompt: Text("Ex. Création du site vitrine"))
                TextField("Délai d'exécution", text: $devis.delaiExecution, prompt: Text("Ex. 4 semaines après acceptation"))
            }

            Section("Conditions") {
                Stepper(value: $devis.validiteJours, in: 1...180, step: 15) {
                    LabeledContent("Validité de l'offre", value: "\(devis.validiteJours) jours")
                }
                LabeledContent("Acompte à la signature") {
                    HStack {
                        TextField("Acompte", value: $devis.pourcentageAcompte, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                        Text("%")
                        if devis.pourcentageAcompte > 0 {
                            Text("soit \(Montant.texte(devis.montantAcompteDemande))").foregroundStyle(.secondary)
                        }
                    }
                }
            }

            LignesEditeur(lignes: devis.lignesOrdonnees, client: devis.client,
                          ajouter: { devis.ajouterLigne($0) },
                          supprimer: { devis.supprimer($0, contexte: contexte) },
                          deplacer: { devis.deplacer($0, de: $1) })

            TotauxSection(totaux: devis.totaux, acomptes: [])

            Section("Notes imprimées sur le devis") {
                TextField("Notes", text: $devis.notes, axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...6)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(devis.numero.map { "Devis \($0) (modification)" } ?? "Nouveau devis")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    apercu = RenduPDF.pdf(ContenuDocument(devis: devis, entreprise: .courante(contexte)))
                } label: {
                    Label("Aperçu", systemImage: "eye")
                }
                Button {
                    do {
                        try Emission.finaliser(devis, entreprise: .courante(contexte), contexte: contexte)
                    } catch {
                        erreur = AlerteErreur(message: error.localizedDescription)
                    }
                } label: {
                    Label("Finaliser", systemImage: "checkmark.seal")
                }
                .help("Attribue un numéro et fige le devis, prêt à envoyer")
            }
        }
        .sheet(item: Binding(get: { apercu.map { DonneesApercu(donnees: $0) } }, set: { apercu = $0?.donnees })) {
            FeuilleApercu(donnees: $0.donnees, nomFichier: ContenuDocument(devis: devis, entreprise: .courante(contexte)).nomFichier)
        }
        .alert("Impossible de finaliser", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }
}

struct DonneesApercu: Identifiable {
    let id = UUID()
    let donnees: Data
}

// MARK: - Devis finalisé

private struct DevisFige: View {
    @Bindable var devis: Devis
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation

    @State private var export = false
    @State private var erreur: AlerteErreur?

    private var entreprise: Entreprise { .courante(contexte) }
    private var factures: [Facture] { devis.factures.sorted { $0.dateCreation < $1.dateCreation } }
    private var aUnSolde: Bool { devis.factures.contains { $0.type == .solde || $0.type == .standard } }

    var body: some View {
        HSplitView {
            Group {
                if let pdf = devis.pdf {
                    ApercuPDF(donnees: pdf)
                } else {
                    ContentUnavailableView("PDF indisponible", systemImage: "doc")
                }
            }
            .frame(minWidth: 420)

            Form {
                Section("Statut") {
                    Picker("Statut", selection: Binding(
                        get: { devis.statut },
                        set: { nouveau in
                            devis.statut = nouveau
                            devis.dateAcceptation = nouveau == .accepte ? Date() : nil
                        }
                    )) {
                        ForEach([StatutDevis.envoye, .accepte, .refuse]) { Text($0.libelle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if let date = devis.dateAcceptation {
                        LabeledContent("Accepté le", value: date.formatted(date: .long, time: .omitted))
                    }
                    if devis.statut == .envoye {
                        LabeledContent("Valable jusqu'au") {
                            HStack(spacing: 6) {
                                Text(devis.dateFinValidite.formatted(date: .long, time: .omitted))
                                if devis.estExpire() { StatutDevisBadge(statut: devis.statut, expire: true) }
                            }
                        }
                    }
                    LabeledContent("Total", value: Montant.texte(devis.totaux.total))
                    if devis.pourcentageAcompte > 0 {
                        LabeledContent("Acompte prévu", value: Montant.texte(devis.montantAcompteDemande))
                    }
                }

                if devis.statut == .accepte {
                    Section("Facturer") {
                        Button("Créer une facture d'acompte") {
                            navigation.ouvrir(Conversion.acompte(depuis: devis, entreprise: entreprise, contexte: contexte))
                        }
                        Button(devis.facturesAcompteEmises.isEmpty ? "Créer la facture" : "Créer la facture de solde") {
                            let f = devis.facturesAcompteEmises.isEmpty
                                ? Conversion.facture(depuis: devis, entreprise: entreprise, contexte: contexte)
                                : Conversion.solde(depuis: devis, entreprise: entreprise, contexte: contexte)
                            navigation.ouvrir(f)
                        }
                        .disabled(aUnSolde)
                    }
                }

                if !factures.isEmpty {
                    Section("Factures liées") {
                        ForEach(factures) { f in
                            Button {
                                navigation.ouvrir(f)
                            } label: {
                                LabeledContent(f.numero ?? "Brouillon", value: "\(f.type.libelle) · \(Montant.texte(f.totaux.netAPayer))")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Button("Envoyer par e-mail…") {
                        do { try EnvoiCourriel.envoyer(devis: devis, entreprise: entreprise) }
                        catch { erreur = AlerteErreur(message: error.localizedDescription) }
                    }
                    .disabled(devis.pdf == nil)
                    .help("Ouvre Mail avec le PDF en pièce jointe")
                    Button("Enregistrer le PDF…") { export = true }.disabled(devis.pdf == nil)
                    Button("Dupliquer en nouveau devis") {
                        navigation.devisOuvert = Conversion.dupliquer(devis, entreprise: entreprise, contexte: contexte)
                    }
                    Button("Modifier (repasser en brouillon)") {
                        devis.statut = .brouillon
                        devis.pdf = nil
                        devis.emetteurFige = nil
                        devis.clientFige = nil
                    }
                    .disabled(!devis.factures.isEmpty)
                    .help("Le numéro est conservé ; le devis sera à finaliser de nouveau")
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
        }
        .navigationTitle("Devis \(devis.numero ?? "")")
        .fileExporter(isPresented: $export, document: FichierPDF(donnees: devis.pdf ?? Data()), contentType: .pdf,
                      defaultFilename: ContenuDocument(devis: devis, entreprise: entreprise).nomFichier) { _ in }
        .alert("Envoi impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }
}

/// Récapitulatif des montants d'un document en cours d'édition.
struct TotauxSection: View {
    let totaux: Totaux
    let acomptes: [AcompteDeduit]
    var libelleNet = "Total à payer"

    var body: some View {
        Section("Totaux") {
            LabeledContent("Prestations HT (chiffre d'affaires)", value: Montant.texte(totaux.prestations))
            if totaux.debours != 0 {
                LabeledContent("Débours (hors chiffre d'affaires)", value: Montant.texte(totaux.debours))
            }
            ForEach(acomptes, id: \.self) { a in
                LabeledContent("Acompte \(a.numero)", value: "− " + Montant.texte(a.montant))
            }
            LabeledContent(libelleNet) {
                Text(Montant.texte(totaux.netAPayer)).bold()
            }
        }
        .monospacedDigit()
    }
}

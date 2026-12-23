import SwiftUI
import SwiftData

/// Réglage d'une facture récurrente : client, rythme, lignes.
struct RecurrenceDetailView: View {
    @Bindable var recurrence: FactureRecurrente
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Environment(EtatStripe.self) private var stripe: EtatStripe?

    @State private var erreur: AlerteErreur?
    @State private var message: String?

    private var fin: Binding<Bool> {
        Binding(get: { recurrence.dateFin != nil },
                set: { recurrence.dateFin = $0 ? Calendar.current.date(byAdding: .year, value: 1, to: recurrence.prochaineDate) : nil })
    }

    private var periodeSuivante: String {
        let p = Recurrences.periode(recurrence.periode, periodicite: recurrence.periodicite, jourDuMois: recurrence.jourDuMois,
                                    le: recurrence.prochaineDate)
        return "du \(p.debut.formatted(date: .long, time: .omitted)) au \(p.fin.formatted(date: .long, time: .omitted))"
    }

    private var facturesPreparees: [Facture] {
        recurrence.factures.sorted { $0.dateCreation > $1.dateCreation }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("État") {
                    HStack {
                        EtatRecurrence(recurrence: recurrence)
                        Button(recurrence.active ? "Suspendre" : "Activer") { basculer() }
                    }
                }
                if let message {
                    Label(message, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            } footer: {
                Text(recurrence.active
                     ? "Le brouillon est préparé à l'ouverture de FactuMac, dès que la date est arrivée. Tu le vérifies puis tu l'émets : rien ne part tout seul."
                     : "Aucun brouillon n'est préparé tant que cette facture récurrente n'est pas active.")
            }

            Section("Client") {
                ChoixClient(client: $recurrence.client)
                TextField("Objet", text: $recurrence.objet)
            }

            Section {
                Picker("Rythme", selection: $recurrence.periodicite) {
                    ForEach(Periodicite.allCases) { Text($0.libelle).tag($0) }
                }
                DatePicker("Prochaine facture", selection: Binding(get: { recurrence.prochaineDate }, set: { recurrence.planifier($0) }),
                           displayedComponents: .date)
                Picker("Prestation facturée", selection: $recurrence.periode) {
                    ForEach(PeriodeFacturee.allCases) { Text($0.libelle).tag($0) }
                }
                LabeledContent("Période imprimée", value: periodeSuivante)
                    .foregroundStyle(.secondary)
                Toggle("S'arrête à une date", isOn: fin)
                if let dateFin = recurrence.dateFin {
                    DatePicker("Dernière facture au plus tard le", selection: Binding(get: { dateFin }, set: { recurrence.dateFin = $0 }),
                               displayedComponents: .date)
                }
            } header: {
                Text("Rythme")
            }

            Section {
                Stepper(value: $recurrence.delaiPaiementJours, in: 0...60, step: 5) {
                    LabeledContent("Délai de paiement", value: recurrence.delaiPaiementJours == 0
                        ? "À réception" : "\(recurrence.delaiPaiementJours) jours")
                }
                if stripe?.estConfigure == true {
                    Toggle("Proposer le paiement par carte", isOn: $recurrence.proposerPaiementCarte)
                }
                TextField("N° de bon de commande du client", text: $recurrence.numeroBonCommande)
                TextField("Lieu d'exécution, s'il diffère de l'adresse du client", text: $recurrence.adresseExecution)
            }

            LignesEditeur(lignes: recurrence.lignesOrdonnees, client: recurrence.client,
                          ajouter: { recurrence.ajouterLigne($0) },
                          supprimer: { recurrence.supprimer($0, contexte: contexte) },
                          deplacer: { recurrence.deplacer($0, de: $1) })

            if recurrence.lignes.contains(where: { $0.type == .debours }) {
                Text("Pour un débours, le numéro de la facture du fournisseur et le justificatif sont à compléter sur chaque brouillon.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            TotauxSection(totaux: recurrence.totaux, acomptes: [], libelleNet: "Montant de chaque facture")

            Section("Notes imprimées sur la facture") {
                TextField("Notes", text: $recurrence.notes, axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...6)
            }

            if !recurrence.factures.isEmpty {
                Section("Factures préparées") {
                    ForEach(facturesPreparees) { f in
                        Button { navigation.ouvrir(f) } label: {
                            HStack {
                                Text(f.numero ?? "Brouillon").monospacedDigit()
                                Text(f.debutPrestation, format: .dateTime.day().month().year()).foregroundStyle(.secondary)
                                Spacer()
                                Text(Montant.texte(f.totaux.netAPayer)).monospacedDigit()
                                BadgeReglement(statut: f.statutReglement())
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Facture récurrente")
        .alert("Pas encore prête", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }

    private func basculer() {
        message = nil
        if recurrence.active {
            recurrence.active = false
            return
        }
        let problemes = Recurrences.problemes(recurrence)
        guard problemes.isEmpty else {
            erreur = AlerteErreur(message: "• " + problemes.joined(separator: "\n• "))
            return
        }
        Recurrences.reprendre(recurrence)
        do {
            // Première échéance aujourd'hui : le brouillon est préparé tout de suite.
            let preparees = try Recurrences.preparer(contexte: contexte).filter { $0.recurrence === recurrence }
            message = preparees.isEmpty
                ? "Prochain brouillon le \(recurrence.prochaineDate.formatted(date: .long, time: .omitted))."
                : "Le brouillon d'aujourd'hui est prêt, dans Factures."
        } catch {
            erreur = AlerteErreur(message: error.localizedDescription)
        }
    }
}

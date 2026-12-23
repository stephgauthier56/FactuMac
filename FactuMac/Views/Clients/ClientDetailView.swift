import SwiftUI
import SwiftData

/// Fiche d'un client : coordonnées, chiffres clés et historique de ses devis et factures.
struct ClientDetailView: View {
    @Bindable var client: Client
    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation

    @State private var edition = false
    @AppStorage(Preferences.modeDebutant) private var simple = true

    private var annee: Int { Calendar.current.component(.year, from: Date()) }

    private var devis: [Devis] { client.devis.sorted { $0.dateCreation > $1.dateCreation } }

    private var factures: [Facture] {
        client.factures.sorted {
            if $0.estEmise != $1.estEmise { return !$0.estEmise }
            return ($0.numero ?? "") > ($1.numero ?? "")
        }
    }

    /// Recettes encaissées cette année (hors débours), comme au livre de recettes.
    private var caAnnee: Decimal {
        client.factures.flatMap(\.paiements)
            .filter { Calendar.current.component(.year, from: $0.date) == annee }
            .reduce(0) { $0 + $1.recette }
    }

    private var resteDu: Decimal { client.factures.reduce(0) { $0 + $1.resteDu } }
    private var enRetard: Bool { client.factures.contains { $0.statutReglement() == .enRetard } }
    private var devisEnAttente: Int { client.devis.filter { $0.statut == .envoye }.count }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 32) {
                    Indicateur(titre: "Encaissé en \(String(annee))", valeur: Montant.texte(caAnnee))
                    Indicateur(titre: "Reste dû", valeur: Montant.texte(resteDu), alerte: enRetard)
                    Indicateur(titre: "Devis en attente", valeur: "\(devisEnAttente)")
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section("Coordonnées") {
                if !client.raisonSociale.isEmpty && !client.nomContact.isEmpty {
                    LabeledContent("Contact", value: client.nomContact)
                }
                LabeledContent("Type", value: client.type.libelle)
                if !client.siret.isEmpty {
                    LabeledContent("SIRET") {
                        Text(IdentifiantsEntreprise.formaterSIRET(client.siret)).monospacedDigit().textSelection(.enabled)
                    }
                }
                if !adresse.isEmpty {
                    LabeledContent("Adresse") { Text(adresse).multilineTextAlignment(.trailing).textSelection(.enabled) }
                }
                if !client.email.isEmpty {
                    LabeledContent("E-mail") {
                        if let url = URL(string: "mailto:\(client.email)") {
                            Link(client.email, destination: url)
                        } else {
                            Text(client.email)
                        }
                    }
                }
                if !client.telephone.isEmpty {
                    LabeledContent("Téléphone") { Text(client.telephone).textSelection(.enabled) }
                }
                if !client.notes.isEmpty {
                    LabeledContent("Notes") { Text(client.notes).multilineTextAlignment(.trailing) }
                }
            }

            Section {
                if devis.isEmpty {
                    Text("Aucun devis").foregroundStyle(.secondary)
                }
                ForEach(devis) { d in
                    Button {
                        navigation.ouvrir(d)
                    } label: {
                        LigneDocument(numero: d.numero ?? "Brouillon",
                                      date: d.numero == nil ? d.dateCreation : d.dateEmission,
                                      objet: d.objet, montant: d.totaux.total) {
                            StatutDevisBadge(statut: d.statut, expire: d.estExpire())
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                HStack {
                    Text("Devis")
                    Spacer()
                    Button("Nouveau devis") {
                        if simple { navigation.nouveauDevisGuide(pour: client, contexte: contexte) }
                        else { navigation.ouvrir(Creation.devis(pour: client, contexte: contexte)) }
                    }
                        .buttonStyle(.link)
                }
            }

            Section {
                if factures.isEmpty {
                    Text("Aucune facture").foregroundStyle(.secondary)
                }
                ForEach(factures) { f in
                    Button {
                        navigation.ouvrir(f)
                    } label: {
                        LigneDocument(numero: f.numero ?? "Brouillon",
                                      date: f.estEmise ? f.dateEmission : f.dateCreation,
                                      objet: f.objet.isEmpty ? f.type.libelle : f.objet,
                                      montant: (f.type == .avoir ? -1 : 1) * f.totaux.netAPayer) {
                            BadgeReglement(statut: f.statutReglement())
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                HStack {
                    Text("Factures")
                    Spacer()
                    Button("Nouvelle facture") {
                        if simple { navigation.nouvelleFactureGuidee(pour: client, contexte: contexte) }
                        else { navigation.ouvrir(Creation.facture(pour: client, contexte: contexte)) }
                    }
                        .buttonStyle(.link)
                }
            }

            if !client.recurrences.isEmpty {
                Section("Factures récurrentes") {
                    ForEach(client.recurrences.sorted { $0.prochaineDate < $1.prochaineDate }) { r in
                        Button {
                            navigation.ouvrir(r)
                        } label: {
                            HStack(spacing: 12) {
                                Text(r.periodicite.libelle).frame(width: 130, alignment: .leading)
                                Text(r.objet).lineLimit(1)
                                Spacer()
                                Text(Montant.texte(r.totaux.netAPayer)).monospacedDigit()
                                EtatRecurrence(recurrence: r).frame(width: 140, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(client.nomAffiche)
        .toolbar {
            ToolbarItem {
                Button { edition = true } label: { Label("Modifier", systemImage: "pencil") }
                    .keyboardShortcut("e", modifiers: .command)
            }
        }
        .sheet(isPresented: $edition) { ClientFormView(client: client) }
    }

    private var adresse: String {
        [client.adresse, client.complementAdresse,
         [client.codePostal, client.ville].filter { !$0.isEmpty }.joined(separator: " "),
         client.pays == "France" ? "" : client.pays]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

/// Une ligne de l'historique d'un client.
private struct LigneDocument<Badge: View>: View {
    let numero: String
    let date: Date
    let objet: String
    let montant: Decimal
    @ViewBuilder let badge: () -> Badge

    var body: some View {
        HStack(spacing: 12) {
            Text(numero).monospacedDigit().frame(width: 110, alignment: .leading)
            Text(date, format: .dateTime.day().month().year())
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
            Text(objet).lineLimit(1)
            Spacer()
            Text(Montant.texte(montant)).monospacedDigit()
            badge().frame(width: 140, alignment: .trailing)
        }
        .contentShape(Rectangle())
    }
}

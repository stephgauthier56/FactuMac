import SwiftUI
import SwiftData

/// Édition des lignes d'un devis ou d'une facture brouillon.
struct LignesEditeur: View {
    let lignes: [Ligne]
    let client: Client?
    let ajouter: (TypeLigne) -> Void
    let supprimer: (Ligne) -> Void
    let deplacer: (Ligne, Int) -> Void

    @State private var mandats = false

    var body: some View {
        Section {
            if lignes.isEmpty {
                Text("Aucune ligne. Ajoutez une prestation pour commencer.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(lignes.enumerated()), id: \.element.id) { index, ligne in
                LigneLigne(ligne: ligne, client: client,
                           peutMonter: index > 0, peutDescendre: index < lignes.count - 1,
                           supprimer: { supprimer(ligne) },
                           deplacer: { deplacer(ligne, $0) })
            }
        } header: {
            HStack {
                Text("Lignes")
                Spacer()
                Menu {
                    Button("Prestation") { ajouter(.prestation) }
                    Button("Frais refacturés (dans le CA)") { ajouter(.frais) }
                    Button("Débours (hors CA, au nom du client)") { ajouter(.debours) }
                    Divider()
                    Button("Mandats de débours du client…") { mandats = true }
                        .disabled(client == nil)
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        } footer: {
            Text("Les frais refacturés (achat à votre nom) entrent dans le chiffre d'affaires. Un débours exige une facture du fournisseur au nom du client et un mandat signé ; il est exclu du CA et des cotisations.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $mandats) {
            if let client { MandatsView(client: client) }
        }
    }
}

private struct LigneLigne: View {
    @Bindable var ligne: Ligne
    let client: Client?
    let peutMonter: Bool
    let peutDescendre: Bool
    let supprimer: () -> Void
    let deplacer: (Int) -> Void

    private var mandatsClient: [MandatDebours] {
        (client?.mandats ?? []).sorted { $0.dateSignature > $1.dateSignature }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Picker("Type", selection: $ligne.type) {
                    ForEach(TypeLigne.allCases) { Text($0.libelle).tag($0) }
                }
                .labelsHidden()
                .frame(width: 140)
                TextField("Désignation", text: $ligne.designation, prompt: Text("Désignation"))
                    .labelsHidden()
                if ligne.type != .debours {
                    TextField("Qté", value: $ligne.quantite, format: .number)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 55)
                    TextField("Unité", text: $ligne.unite, prompt: Text("unité"))
                        .labelsHidden()
                        .frame(width: 55)
                }
                TextField("Prix", value: $ligne.prixUnitaire, format: Montant.style)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 95)
                    .help(ligne.type == .debours ? "Montant exact de la facture du fournisseur" : "Prix unitaire HT")
                Text(Montant.texte(ligne.montant))
                    .monospacedDigit()
                    .frame(width: 95, alignment: .trailing)
                Menu {
                    Button("Monter") { deplacer(-1) }.disabled(!peutMonter)
                    Button("Descendre") { deplacer(1) }.disabled(!peutDescendre)
                    Divider()
                    Button("Supprimer la ligne", role: .destructive, action: supprimer)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if ligne.type == .debours {
                HStack(spacing: 8) {
                    TextField("Fournisseur", text: $ligne.fournisseur, prompt: Text("Fournisseur"))
                    TextField("N° facture fournisseur", text: $ligne.referenceFournisseur, prompt: Text("N° de sa facture"))
                    Picker("Mandat", selection: $ligne.mandat) {
                        Text("Aucun mandat").tag(MandatDebours?.none)
                        ForEach(mandatsClient) { Text($0.libelle).tag(MandatDebours?.some($0)) }
                    }
                    .frame(maxWidth: 260)
                    Toggle("Facture au nom du client", isOn: $ligne.justificatifAuNomDuClient)
                }
                .font(.callout)
                .padding(.leading, 148)
            } else {
                HStack(spacing: 8) {
                    Text("Remise")
                        .foregroundStyle(.secondary)
                    TextField("Remise", value: $ligne.remise, format: Montant.style)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 95)
                }
                .font(.callout)
                .padding(.leading, 148)
                .opacity(ligne.remise == 0 ? 0.6 : 1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Mandats par lesquels un client autorise des achats en son nom.
struct MandatsView: View {
    let client: Client
    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer

    private var mandats: [MandatDebours] {
        client.mandats.sorted { $0.dateSignature > $1.dateSignature }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach(mandats) { mandat in
                        MandatLigne(mandat: mandat) {
                            contexte.delete(mandat)
                        }
                    }
                    Button("Nouveau mandat") {
                        let m = MandatDebours(client: client, nature: "Hébergement et licences", plafond: 500)
                        contexte.insert(m)
                    }
                } header: {
                    Text("Mandats de débours – \(client.nomAffiche)")
                } footer: {
                    Text("Le mandat écrit, signé par le client, précise la nature des achats autorisés et un montant maximum. Conservez-en une copie.")
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Terminé") { fermer() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(minWidth: 620, minHeight: 360)
    }
}

private struct MandatLigne: View {
    @Bindable var mandat: MandatDebours
    let supprimer: () -> Void

    var body: some View {
        HStack {
            TextField("Nature", text: $mandat.nature, prompt: Text("Nature des achats"))
                .labelsHidden()
            DatePicker("Signé le", selection: $mandat.dateSignature, displayedComponents: .date)
                .labelsHidden()
                .frame(width: 110)
            TextField("Plafond", value: $mandat.plafond, format: Montant.style)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 95)
            Text("utilisé \(Montant.texte(mandat.montantConsomme))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing)
            Button(role: .destructive, action: supprimer) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(!mandat.lignes.isEmpty)
            .help(mandat.lignes.isEmpty ? "Supprimer" : "Ce mandat est utilisé par des lignes")
        }
    }
}

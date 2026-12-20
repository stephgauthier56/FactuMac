import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Création ou modification d'un achat. `modele` préremplit une création (achat récurrent).
struct AchatFormView: View {
    let achat: Achat?
    var modele: Achat? = nil

    @Environment(\.modelContext) private var contexte
    @Environment(\.dismiss) private var fermer
    @Query private var achats: [Achat]

    @State private var date = Date()
    @State private var fournisseur = ""
    @State private var designation = ""
    @State private var numeroFacture = ""
    @State private var categorie: CategorieAchat = .hebergement
    @State private var destination: DestinationAchat = .debours
    @State private var reglement: ReglementAchat = .carte
    @State private var montant: Decimal = 0
    @State private var tva: Decimal = 0
    @State private var client: Client?
    @State private var auNomDuClient = true
    @State private var notes = ""
    @State private var justificatif: Data?
    @State private var nomJustificatif = ""

    @State private var choixFichier = false
    @State private var survol = false
    @State private var erreur: String?

    private var fournisseursConnus: [String] {
        let t = fournisseur.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        return Array(Set(achats.map(\.fournisseur)))
            .filter { $0.localizedCaseInsensitiveContains(t) && $0 != t }
            .sorted()
            .prefix(6)
            .map { $0 }
    }

    private var probleme: String? {
        if designation.trimmingCharacters(in: .whitespaces).isEmpty { return "Indiquez ce qui a été acheté." }
        if montant <= 0 { return "Le montant doit être positif." }
        if destination != .interne && client == nil { return "Choisissez le client à qui refacturer l'achat." }
        return nil
    }

    private var dejaRefacture: Bool { achat?.etatRefacturation == .refacture }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    TextField("Fournisseur", text: $fournisseur, prompt: Text("Ex. o2switch, OVHcloud, Elementor"))
                        .textInputSuggestions {
                            ForEach(fournisseursConnus, id: \.self) { Text($0).textInputCompletion($0) }
                        }
                    TextField("Désignation", text: $designation, prompt: Text("Ex. Hébergement annuel site boulangerie"), axis: .vertical)
                        .lineLimit(1...3)
                    Picker("Catégorie", selection: $categorie) {
                        ForEach(CategorieAchat.allCases) { Text($0.libelle).tag($0) }
                    }
                    TextField("N° de sa facture", text: $numeroFacture)
                }
                Section {
                    TextField("Montant payé (TTC)", value: $montant, format: Montant.style)
                    TextField("Dont TVA", value: $tva, format: Montant.style)
                    Picker("Réglé par", selection: $reglement) {
                        ForEach(ReglementAchat.allCases) { Text($0.libelle).tag($0) }
                    }
                } footer: {
                    Text("En franchise de TVA, la TVA payée n'est pas récupérable : c'est le montant TTC qui compte, et qui se refacture.")
                }
                Section {
                    Picker("Achat", selection: $destination) {
                        ForEach(DestinationAchat.allCases) { Text($0.libelle).tag($0) }
                    }
                    .disabled(dejaRefacture)
                    if destination != .interne {
                        ChoixClient(client: $client, desactive: dejaRefacture)
                    }
                    if destination == .debours {
                        Toggle("La facture du fournisseur est au nom du client", isOn: $auNomDuClient)
                    }
                } footer: {
                    switch destination {
                    case .debours:
                        Text(auNomDuClient
                             ? "Refacturé au centime près, hors chiffre d'affaires et hors cotisations. Il faut aussi un mandat signé du client."
                             : "Sans facture au nom du client, ce n'est pas un débours : choisissez « Refacturé (dans le CA) ».")
                            .foregroundStyle(auNomDuClient ? Color.secondary : Color.red)
                    case .frais:
                        Text("Acheté à votre nom puis refacturé : le montant refacturé entre dans le chiffre d'affaires.")
                    case .interne:
                        Text("En micro-entreprise, les dépenses ne se déduisent pas : le registre sert à garder les justificatifs.")
                    }
                }
                Section("Justificatif") {
                    zoneJustificatif
                }
                Section {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .formStyle(.grouped)
            HStack {
                if let probleme, !(designation.isEmpty && montant == 0) {
                    Text(probleme).font(.callout).foregroundStyle(.red)
                }
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer", action: enregistrer)
                    .keyboardShortcut(.defaultAction)
                    .disabled(probleme != nil)
            }
            .padding()
        }
        .frame(width: 520, height: 680)
        .onAppear(perform: charger)
        .fileImporter(isPresented: $choixFichier, allowedContentTypes: Justificatif.types) { resultat in
            if case .success(let url) = resultat { importer(url) }
        }
        .alert("Fichier illisible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur ?? "")
        }
    }

    @ViewBuilder private var zoneJustificatif: some View {
        if justificatif != nil {
            HStack {
                Image(systemName: "doc.fill").foregroundStyle(.secondary)
                Text(nomJustificatif.isEmpty ? "Justificatif" : nomJustificatif).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Ouvrir") { ouvrir() }
                Button("Remplacer…") { choixFichier = true }
                Button(role: .destructive) {
                    justificatif = nil
                    nomJustificatif = ""
                } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Retirer le justificatif")
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.doc").font(.title2).foregroundStyle(.secondary)
                Text("Déposez ici la facture du fournisseur (PDF ou image)").foregroundStyle(.secondary)
                Button("Choisir un fichier…") { choixFichier = true }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                .foregroundStyle(survol ? Color.accentColor : Color.secondary.opacity(0.4)))
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                importer(url)
                return true
            } isTargeted: { survol = $0 }
        }
    }

    private func importer(_ url: URL) {
        do {
            (justificatif, nomJustificatif) = try Justificatif.lire(url)
        } catch {
            erreur = error.localizedDescription
        }
    }

    private func ouvrir() {
        guard let justificatif else { return }
        let nom = nomJustificatif.isEmpty ? "Justificatif.pdf" : nomJustificatif
        do { try Justificatif.ouvrir(justificatif, nom: nom) } catch { erreur = error.localizedDescription }
    }

    private func charger() {
        if let a = achat ?? modele {
            fournisseur = a.fournisseur
            designation = a.designation
            categorie = a.categorie
            destination = a.destination
            reglement = a.reglement
            montant = a.montant
            tva = a.tva
            client = a.client
            auNomDuClient = a.auNomDuClient
            notes = a.notes
        }
        if let achat {
            date = achat.date
            numeroFacture = achat.numeroFacture
            justificatif = achat.justificatif
            nomJustificatif = achat.nomJustificatif
        }
    }

    private func enregistrer() {
        guard probleme == nil else { return }
        let a = achat ?? Achat()
        if achat == nil { contexte.insert(a) }
        a.date = date
        a.fournisseur = fournisseur.trimmingCharacters(in: .whitespacesAndNewlines)
        a.designation = designation.trimmingCharacters(in: .whitespacesAndNewlines)
        a.numeroFacture = numeroFacture.trimmingCharacters(in: .whitespaces)
        a.categorie = categorie
        a.destination = destination
        a.reglement = reglement
        a.montant = montant
        a.tva = tva
        a.client = destination == .interne ? nil : client
        a.auNomDuClient = destination == .debours && auNomDuClient
        a.notes = notes
        if a.justificatif != justificatif { a.justificatif = justificatif }
        a.nomJustificatif = nomJustificatif
        // Vérifié à l'enregistrement : la facture reçue par Super PDP est classée.
        a.aVerifier = false
        // Les brouillons qui reprennent l'achat suivent la correction ; les factures émises ne changent plus.
        for l in a.lignes where l.facture != nil && l.facture?.estEmise != true {
            l.reprendre(a)
        }
        fermer()
    }
}

import SwiftUI
import SwiftData

/// Parcours pas à pas pour créer une facture ou un devis : une question par écran, cinq étapes.
/// Le brouillon est enregistré au fur et à mesure : on peut quitter et reprendre plus tard.
struct AssistantView: View {
    let assistant: Assistant
    private var document: DocumentAssistant { assistant.document }

    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation
    @Environment(EtatStripe.self) private var stripe: EtatStripe?
    @Environment(EtatSuperPDP.self) private var superpdp: EtatSuperPDP?

    @State private var etape = 1
    @State private var validationEnCours = false
    @State private var apercu: Data?
    @State private var erreur: AlerteErreur?
    @State private var export = false
    @State private var editionClient: Client?

    private var entreprise: Entreprise { .courante(contexte) }

    var body: some View {
        VStack(spacing: 0) {
            enTete
            ScrollView {
                HStack(alignment: .top, spacing: 32) {
                    VStack(alignment: .leading, spacing: 22) {
                        contenuEtape
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    if etape < 5 {
                        RecapitulatifAssistant(document: document, etape: etape)
                            .frame(width: 260)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity, alignment: etape == 5 ? .center : .leading)
            }
            .id(etape) // chaque étape s'ouvre en haut de page
            if etape < 5 { piedDePage }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(etape == 5 ? "C'est fait" : (document.estDevis ? "Nouveau devis" : "Nouvelle facture"))
        .onAppear { etape = document.estTermine ? 5 : assistant.etapeInitiale }
        // « Enregistré automatiquement » : à chaque étape et après chaque modification du montant ou des lignes.
        .onChange(of: etape) { enregistrer() }
        .onChange(of: document.lignes.count) { enregistrer() }
        .onChange(of: document.total) { enregistrer() }
        .onDisappear { enregistrer() }
        .sheet(item: Binding(get: { apercu.map { DonneesApercu(donnees: $0) } }, set: { apercu = $0?.donnees })) {
            FeuilleApercu(donnees: $0.donnees, nomFichier: document.contenu(entreprise).nomFichier)
        }
        .sheet(item: $editionClient) { ClientFormView(client: $0) }
        .fileExporter(isPresented: $export, document: FichierPDF(donnees: document.pdf ?? Data()), contentType: .pdf,
                      defaultFilename: document.contenu(entreprise).nomFichier) { _ in }
        .alert("Petit souci", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }

    // MARK: En-tête et pied

    private var enTete: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(document.estDevis ? "Nouveau devis" : "Nouvelle facture") · étape \(etape) sur 5")
                    .font(.headline)
                Spacer()
                if etape < 5 {
                    Label("Enregistré automatiquement", systemImage: "checkmark")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Mode avancé") { modeAvance() }
                        .buttonStyle(.link)
                        .help("Ouvrir ce brouillon dans le formulaire complet")
                    Button("Quitter, je reprendrai plus tard") { quitter() }
                        .buttonStyle(.link)
                }
            }
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { i in
                    Capsule()
                        .fill(i <= etape ? (etape == 5 ? Color.green : Color.accentColor) : Color.secondary.opacity(0.25))
                        .frame(height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Étape \(etape) sur 5")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var piedDePage: some View {
        HStack {
            if etape > 1 {
                Button { withAnimation { etape -= 1 } } label: {
                    Label("Retour", systemImage: "arrow.left").padding(.horizontal, 8).padding(.vertical, 4)
                }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
            }
            Spacer()
            if let raison = blocage {
                Text(raison).font(.callout).foregroundStyle(.secondary)
            }
            if validationEnCours { ProgressView().controlSize(.small) }
            Button(action: suivant) {
                Text(etape == 4 ? (document.estDevis ? "Valider le devis" : "Valider la facture") : "Suivant")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(blocage != nil || validationEnCours)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 18)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// Ce qui empêche de passer à l'étape suivante, dit simplement.
    private var blocage: String? {
        switch etape {
        case 1: return document.client == nil ? "Choisis un client pour continuer" : nil
        case 2:
            let remplies = document.lignes.filter { !$0.designation.trimmingCharacters(in: .whitespaces).isEmpty }
            if remplies.isEmpty { return "Choisis ou décris au moins une prestation" }
            if remplies.contains(where: { $0.montant <= 0 }) { return "Indique un prix pour chaque ligne" }
            return nil
        case 4: return document.problemes(entreprise).isEmpty ? nil : "Corrige d'abord les points en orange"
        default: return nil
        }
    }

    // MARK: Étapes

    @ViewBuilder private var contenuEtape: some View {
        switch etape {
        case 1: EtapeClient(document: document) { withAnimation { etape = 2 } }
        case 2: EtapePrestations(document: document)
        case 3:
            switch document {
            case .facture(let f): EtapeDatesFacture(facture: f)
            case .devis(let d): EtapeConditionsDevis(devis: d)
            }
        case 4:
            EtapeVerification(document: document, entreprise: entreprise,
                              allerA: { e in withAnimation { etape = e } },
                              apercu: { apercu = RenduPDF.pdf(document.contenu(entreprise)) },
                              modifierClient: { editionClient = document.client },
                              ouvrirEntreprise: {
                                  navigation.assistant = nil
                                  navigation.rubrique = .entreprise
                              })
        default:
            EtapeTerminee(document: document,
                          envoyer: {
                              do { try document.envoyerParCourriel(entreprise) }
                              catch { erreur = AlerteErreur(message: error.localizedDescription) }
                          },
                          enregistrer: { export = true },
                          accueil: {
                              navigation.assistant = nil
                              navigation.rubrique = .accueil
                          },
                          encore: {
                              if document.estDevis { navigation.nouveauDevisGuide(contexte: contexte) }
                              else { navigation.nouvelleFactureGuidee(contexte: contexte) }
                          })
        }
    }

    // MARK: Actions

    private func suivant() {
        guard blocage == nil else { return }
        switch etape {
        case 2:
            document.nettoyer(contexte: contexte)
            if document.objet.trimmingCharacters(in: .whitespaces).isEmpty, let premiere = document.lignes.first {
                document.objet = premiere.designation
            }
            withAnimation { etape = 3 }
        case 4:
            guard !validationEnCours else { return }
            validationEnCours = true
            Task {
                defer { validationEnCours = false }
                do {
                    try await document.valider(entreprise, contexte: contexte, stripe: stripe, superpdp: superpdp)
                    withAnimation { etape = 5 }
                } catch {
                    erreur = AlerteErreur(message: error.localizedDescription)
                }
            }
        default:
            withAnimation { etape += 1 }
        }
    }

    private func enregistrer() {
        guard contexte.hasChanges else { return }
        do { try contexte.save() } catch { erreur = AlerteErreur(message: error.localizedDescription) }
    }

    private func quitter() {
        document.supprimerSiVide(contexte: contexte)
        navigation.assistant = nil
        navigation.rubrique = .accueil
    }

    private func modeAvance() {
        enregistrer()
        navigation.modeAvanceDemande = true
    }
}

// MARK: - Éléments communs

/// Titre d'étape : une question en grand et une phrase d'aide.
struct QuestionAssistant: View {
    let question: String
    let aide: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question).font(.system(size: 30, weight: .bold))
            Text(aide).font(.title3).foregroundStyle(.secondary)
        }
    }
}

/// Grande carte à choisir d'un clic.
struct CarteChoix: View {
    let titre: String
    var detail: String = ""
    var choisi = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(titre).font(.title3.weight(.semibold)).lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if choisi {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(choisi ? Color.accentColor.opacity(0.1) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(choisi ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: choisi ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choisi ? .isSelected : [])
    }
}

/// Pastille de choix rapide (dates, délais).
struct PastilleChoix: View {
    let titre: String
    let choisi: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(titre)
                .font(.body.weight(choisi ? .semibold : .regular))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .foregroundStyle(choisi ? Color.white : Color.primary)
                .background(choisi ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay { Capsule().strokeBorder(choisi ? Color.accentColor : Color.secondary.opacity(0.35)) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choisi ? .isSelected : [])
    }
}

/// Encadré d'information ou d'avertissement.
struct EncadreAssistant: View {
    let texte: String
    var symbole = "info.circle"
    var couleur: Color = .accentColor

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbole).foregroundStyle(couleur)
            Text(texte).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(couleur.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Panneau « Ta facture jusqu'ici » : rien à retenir d'une étape à l'autre.
private struct RecapitulatifAssistant: View {
    let document: DocumentAssistant
    let etape: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(document.possessif.prefix(1).uppercased() + document.possessif.dropFirst() + " jusqu'ici")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                element("Client", document.client?.nomAffiche)
                element("Prestation", etape > 1 ? prestations : nil)
                element(document.estDevis ? "Conditions" : "Dates", etape > 3 ? dates : nil)
                element("Montant", etape > 1 && document.total > 0 ? Montant.texte(document.total) : nil)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.2)) }
        }
    }

    private var prestations: String? {
        let l = document.lignes.filter { !$0.designation.isEmpty }
        guard let premiere = l.first else { return nil }
        return l.count > 1 ? "\(premiere.designation) et \(l.count - 1) autre\(l.count > 2 ? "s" : "")" : premiere.designation
    }

    private var dates: String? {
        switch document {
        case .facture(let f): TexteAssistant.periode(f)
        case .devis(let d): "Valable \(d.validiteJours) jours"
        }
    }

    private func element(_ titre: String, _ valeur: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titre).font(.caption).foregroundStyle(.secondary)
            Text(valeur ?? "à venir").foregroundStyle(valeur == nil ? .tertiary : .primary)
        }
    }
}

/// Phrases réutilisées par le parcours.
enum TexteAssistant {
    static let francais = Locale(identifier: "fr_FR")

    static func periode(_ f: Facture) -> String {
        let cal = Calendar.current
        if let fin = f.finPrestation {
            let mois = cal.dateInterval(of: .month, for: f.debutPrestation)
            if let mois, cal.isDate(f.debutPrestation, inSameDayAs: mois.start),
               cal.isDate(fin, inSameDayAs: cal.date(byAdding: .day, value: -1, to: mois.end)!) {
                let t = f.debutPrestation.formatted(.dateTime.month(.wide).year().locale(francais))
                return t.prefix(1).uppercased() + t.dropFirst()
            }
            return "Du \(f.debutPrestation.formatted(date: .abbreviated, time: .omitted)) au \(fin.formatted(date: .abbreviated, time: .omitted))"
        }
        return "Le \(f.debutPrestation.formatted(date: .long, time: .omitted))"
    }

    static func echeance(_ f: Facture, depuis jour: Date = Date()) -> String {
        guard f.delaiPaiementJours > 0 else { return "à réception" }
        let date = Calendar.current.date(byAdding: .day, value: f.delaiPaiementJours, to: jour) ?? jour
        return "avant le \(date.formatted(date: .long, time: .omitted))"
    }
}

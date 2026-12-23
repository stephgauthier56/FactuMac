import SwiftUI
import SwiftData

/// Accueil du mode débutant : une question, trois gros boutons, une seule tâche mise en avant.
struct AccueilSimple: View {
    let tableau: TableauDeBord
    let entreprise: Entreprise?
    let declarations: [DeclarationURSSAF]
    var alertes: [AlerteSeuil] = []

    @Environment(\.modelContext) private var contexte
    @Environment(Navigation.self) private var navigation

    @State private var rang = 0
    @State private var paiement = false
    @State private var erreur: AlerteErreur?

    private var taches: [Tache] {
        tableau.taches(periodicite: entreprise?.periodiciteURSSAF ?? .mensuelle,
                       declarees: Set(declarations.map(\.periode)),
                       debutActivite: entreprise?.dateDebutActivite)
    }

    var body: some View {
        let taches = taches
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 8) {
                    Text(salutation).font(.system(size: 32, weight: .bold))
                    Text("Que veux-tu faire ?").font(.title2).foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                if !alertes.isEmpty {
                    BandeauSeuils(alertes: alertes) { navigation.rubrique = .urssaf }
                        .frame(maxWidth: 1000)
                }

                HStack(spacing: 18) {
                    GrosBouton(titre: "Faire une facture", detail: "5 petites étapes, environ 2 minutes",
                               symbole: "doc.richtext", principal: true) {
                        navigation.nouvelleFactureGuidee(contexte: contexte)
                    }
                    GrosBouton(titre: "Faire un devis", detail: "Le même parcours, pour proposer un prix",
                               symbole: "doc.text") {
                        navigation.nouveauDevisGuide(contexte: contexte)
                    }
                    GrosBouton(titre: "J'ai été payé", detail: "Noter un virement, une carte ou un Wero",
                               symbole: "checkmark.circle") {
                        paiement = true
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 1000)

                if !taches.isEmpty {
                    carteTache(taches[rang % taches.count], numero: rang % taches.count + 1, sur: taches.count)
                        .frame(maxWidth: 1000)
                } else {
                    Label("Rien d'urgent aujourd'hui. Profites-en !", systemImage: "sun.max")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 28) {
                    Text("Encaissé ce mois-ci : **\(Montant.texte(tableau.recettesMois))**")
                    Text("À encaisser : **\(Montant.texte(tableau.totalDu))**")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $paiement) { ChoixEncaissementView() }
        .alert("Petit souci", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK") {}
        } message: {
            Text(erreur?.message ?? "")
        }
    }

    private var salutation: String {
        let heure = Calendar.current.component(.hour, from: Date())
        let debut = heure >= 18 ? "Bonsoir" : "Bonjour"
        guard let nom = entreprise?.nom, let prenom = nom.split(separator: " ").first else { return debut }
        return "\(debut) \(prenom)"
    }

    // MARK: La tâche du jour

    private func carteTache(_ tache: Tache, numero: Int, sur total: Int) -> some View {
        let d = description(tache)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(total > 1 ? "La chose à faire maintenant" : "La seule chose à faire aujourd'hui")
                    .font(.headline)
                Spacer()
                if total > 1 {
                    Text("\(numero) sur \(total)").font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 16) {
                Image(systemName: d.symbole)
                    .font(.title)
                    .foregroundStyle(d.couleur)
                    .frame(width: 50, height: 50)
                    .background(d.couleur.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.titre).font(.title3)
                    Text(d.detail).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button { agir(tache) } label: {
                    Text(d.action).font(.body.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 3)
                }
                .buttonStyle(.borderedProminent)
                .tint(d.couleur)
                .controlSize(.large)
                if total > 1 {
                    Button("Plus tard") { withAnimation { rang += 1 } }
                        .buttonStyle(.link)
                        .help("Voir la tâche suivante")
                }
            }
        }
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.secondary.opacity(0.2)) }
    }

    private struct Description {
        let titre: String
        let detail: String
        let action: String
        let symbole: String
        let couleur: Color
    }

    private func description(_ tache: Tache) -> Description {
        let jour = tableau.jour
        func jours(depuis date: Date) -> Int {
            Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                            to: Calendar.current.startOfDay(for: jour)).day ?? 0
        }
        switch tache {
        case .relance(let f):
            let n = jours(depuis: f.dateEcheance)
            return Description(titre: "Relancer \(f.nomClient)",
                               detail: "Facture \(f.numero ?? "") de \(Montant.texte(f.resteDu)), attendue depuis \(n) jour\(n > 1 ? "s" : "")" + (f.resumeRelances.map { ", \($0)" } ?? ""),
                               action: "Préparer l'e-mail de relance", symbole: "clock.badge.exclamationmark", couleur: .orange)
        case .urssaf(let p, let retard):
            return Description(titre: "Déclarer ton chiffre d'affaires à l'URSSAF",
                               detail: "\(p.libelle) · \(retard ? "en retard, échéance le" : "avant le") \(p.echeance.formatted(date: .long, time: .omitted))",
                               action: "Voir le montant à déclarer", symbole: "building.columns", couleur: retard ? .red : .blue)
        case .devisExpire(let d):
            return Description(titre: "Relancer \(d.nomClient) pour son devis",
                               detail: "Devis \(d.numero ?? "") de \(Montant.texte(d.totaux.total)), sans réponse",
                               action: "Ouvrir le devis", symbole: "paperplane", couleur: .orange)
        case .aFacturer(let d):
            return Description(titre: "Facturer \(d.nomClient)",
                               detail: "Devis \(d.numero ?? "") accepté, \(Montant.texte(d.totaux.total))",
                               action: "Faire la facture", symbole: "checkmark.seal", couleur: .green)
        case .brouillonFacture(let f) where f.recurrence != nil:
            return Description(titre: "Vérifier la facture récurrente de \(f.nomClient)",
                               detail: "\(f.objet.isEmpty ? "" : f.objet + " · ")\(Montant.texte(f.totaux.netAPayer)), prête à émettre",
                               action: "Vérifier et émettre", symbole: "arrow.triangle.2.circlepath", couleur: .blue)
        case .brouillonFacture(let f):
            return Description(titre: "Terminer ta facture pour \(f.nomClient)",
                               detail: f.objet.isEmpty ? "Brouillon commencé le \(f.dateCreation.formatted(date: .abbreviated, time: .omitted))" : f.objet,
                               action: "Reprendre", symbole: "pencil", couleur: .blue)
        case .brouillonDevis(let d):
            return Description(titre: "Terminer ton devis pour \(d.nomClient)",
                               detail: d.objet.isEmpty ? "Brouillon commencé le \(d.dateCreation.formatted(date: .abbreviated, time: .omitted))" : d.objet,
                               action: "Reprendre", symbole: "pencil", couleur: .blue)
        }
    }

    private func agir(_ tache: Tache) {
        switch tache {
        case .relance(let f):
            do { try EnvoiCourriel.relancer(facture: f, entreprise: .courante(contexte)) }
            catch { erreur = AlerteErreur(message: error.localizedDescription) }
        case .urssaf:
            navigation.rubrique = .urssaf
        case .devisExpire(let d):
            navigation.ouvrir(d)
        case .aFacturer(let d):
            navigation.ouvrir(d)
        case .brouillonFacture(let f):
            navigation.reprendre(.facture(f))
        case .brouillonDevis(let d):
            navigation.reprendre(.devis(d))
        }
    }
}

/// Gros bouton de l'accueil simplifié.
private struct GrosBouton: View {
    let titre: String
    let detail: String
    let symbole: String
    var principal = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: symbole).font(.system(size: 30))
                Text(titre).font(.title2.weight(.bold))
                Text(detail).font(.callout).opacity(principal ? 0.9 : 1).foregroundStyle(principal ? Color.white : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(principal ? Color.white : Color.primary)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity, alignment: .topLeading)
            .background(principal ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(principal ? Color.clear : Color.secondary.opacity(0.25)) }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

/// « J'ai été payé » : choisir la facture concernée, puis saisir l'encaissement.
struct ChoixEncaissementView: View {
    @Query(filter: #Predicate<Facture> { $0.estEmise }) private var factures: [Facture]
    @Environment(\.dismiss) private var fermer
    @State private var choisie: Facture?
    @State private var releve = false

    private var aEncaisser: [Facture] { Facture.aEncaisser(factures) }

    var body: some View {
        if let choisie {
            SaisiePaiementView(facture: choisie)
        } else if releve {
            ImportReleveView()
        } else {
            VStack(alignment: .leading, spacing: 18) {
                QuestionAssistant(question: "Qui t'a payé ?", aide: "Choisis la facture réglée.")
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(aEncaisser) { f in
                            CarteChoix(titre: "\(f.nomClient) · \(Montant.texte(f.resteDu))",
                                       detail: "Facture \(f.numero ?? "") du \(f.dateEmission.formatted(date: .abbreviated, time: .omitted))") {
                                choisie = f
                            }
                        }
                        if aEncaisser.isEmpty {
                            Text("Aucune facture n'attend de paiement.").foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Button("Importer un relevé de ma banque…") { releve = true }
                        .disabled(aEncaisser.isEmpty)
                        .help("FactuMac retrouve les virements reçus et les factures qu'ils règlent")
                    Spacer()
                    Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(28)
            .frame(width: 560, height: 520)
        }
    }
}

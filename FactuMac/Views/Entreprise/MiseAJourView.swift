import SwiftUI

/// Réglages de mise à jour, dans la fenêtre Réglages de l'app (⌘,).
struct MiseAJourView: View {
    @Environment(MiseAJour.self) private var maj
    @AppStorage(Preferences.modeDebutant) private var simple = true

    var body: some View {
        @Bindable var maj = maj
        Form {
            Section {
                Toggle("Affichage simple", isOn: $simple)
            } header: {
                Text("Interface")
            } footer: {
                Text("Accueil épuré et création des factures et devis pas à pas, une question à la fois. Le formulaire complet reste accessible par « Mode avancé ».")
            }
            SauvegardeSection()
            Section("Mises à jour") {
                Toggle("Rechercher automatiquement les mises à jour", isOn: $maj.verificationAutomatique)
                Toggle("Accepter les pré-versions", isOn: $maj.accepterPreversions)
                Text("Les pré-versions apportent les nouveautés plus tôt, mais peuvent contenir des défauts.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Rechercher maintenant") { maj.verifierMaintenant() }
                        .disabled(!maj.peutVerifier)
                    Spacer()
                    if let d = maj.derniereVerification {
                        Text("Dernière recherche : \(d.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !MiseAJour.estConfiguree {
                    Label("Mise à jour automatique non configurée dans cette version.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Section {
                LabeledContent("Version installée", value: Bundle.main.versionLisible)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension Bundle {
    var versionLisible: String {
        let v = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

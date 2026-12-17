import AppKit
import SwiftUI

/// Réglages de sauvegarde, dans la fenêtre Réglages (⌘,).
struct SauvegardeSection: View {
    @Environment(Sauvegardes.self) private var sauvegardes
    @Environment(GestionBases.self) private var bases
    @State private var message: String?

    var body: some View {
        @Bindable var s = sauvegardes
        Section {
            Toggle("Sauvegarder automatiquement", isOn: $s.automatique)
            Picker("Fréquence", selection: $s.intervalleJours) {
                Text("Chaque jour").tag(1)
                Text("Chaque semaine").tag(7)
            }
            .disabled(!sauvegardes.automatique)
            Stepper("Garder les \(sauvegardes.conserver) dernières", value: $s.conserver, in: 5...365, step: 5)
            LabeledContent("Dossier") {
                HStack {
                    Text(nomDossier).lineLimit(1).truncationMode(.middle)
                    Button("Choisir…") { ActionsSauvegarde.choisirDossier(sauvegardes) }
                }
            }
            if sauvegardes.dossierChoisi == nil {
                Label("Les sauvegardes restent sur ce Mac. Choisissez un dossier dans iCloud Drive pour les garder à l'abri en cas de perte du Mac.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let e = sauvegardes.derniereErreur {
                Label(e, systemImage: "xmark.octagon").font(.caption).foregroundStyle(.red)
            }
            HStack {
                Button(sauvegardes.enCours ? "Sauvegarde…" : "Sauvegarder maintenant") {
                    message = ActionsSauvegarde.sauvegarder(sauvegardes)
                }
                .disabled(sauvegardes.enCours)
                Button("Restaurer…") { message = ActionsSauvegarde.restaurer(sauvegardes, bases: bases) }
                Button("Afficher") { ActionsSauvegarde.afficher(sauvegardes) }
                Spacer()
                Text(derniere).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Sauvegarde")
        } footer: {
            Text("Toutes les bases sauf celles de démonstration, avec leurs PDF archivés. Restaurer crée une nouvelle base sans rien effacer.")
        }
        .alert("Sauvegarde", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }

    private var nomDossier: String {
        guard let d = sauvegardes.dossierChoisi else { return "Dans l'app (ce Mac)" }
        return sauvegardes.estDansICloud ? "iCloud Drive › \(d.lastPathComponent)" : d.path
    }

    private var derniere: String {
        guard let d = sauvegardes.derniere else { return "Aucune sauvegarde" }
        return "Dernière : \(d.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// Actions partagées entre les Réglages et le menu Base.
@MainActor
enum ActionsSauvegarde {
    /// Ouvre le panneau de choix du dossier, placé sur iCloud Drive.
    static func choisirDossier(_ sauvegardes: Sauvegardes) {
        let panneau = NSOpenPanel()
        panneau.canChooseDirectories = true
        panneau.canChooseFiles = false
        panneau.canCreateDirectories = true
        panneau.allowsMultipleSelection = false
        panneau.prompt = "Sauvegarder ici"
        panneau.message = "Choisissez où ranger les sauvegardes. Conseil : créez un dossier « Sauvegardes FactuMac » dans iCloud Drive."
        panneau.directoryURL = sauvegardes.dossierChoisi ?? Sauvegardes.iCloudDrive
        guard panneau.runModal() == .OK, let url = panneau.url else { return }
        do { try sauvegardes.choisirDossier(url) } catch { sauvegardes.derniereErreur = error.localizedDescription }
    }

    /// Lance une sauvegarde et renvoie le message à afficher.
    static func sauvegarder(_ sauvegardes: Sauvegardes) -> String {
        do {
            let crees = try sauvegardes.sauvegarderMaintenant()
            let n = crees.count
            let texte = n == 0 ? "Aucune base à sauvegarder (les bases de démonstration sont ignorées)."
                : n == 1 ? "1 base sauvegardée." : "\(n) bases sauvegardées."
            return [texte, sauvegardes.derniereErreur].compactMap { $0 }.joined(separator: "\n\n")
        } catch {
            return error.localizedDescription
        }
    }

    /// Choisit un dossier de sauvegarde et le restaure comme nouvelle base.
    static func restaurer(_ sauvegardes: Sauvegardes, bases: GestionBases) -> String? {
        let panneau = NSOpenPanel()
        panneau.canChooseDirectories = true
        panneau.canChooseFiles = false
        panneau.allowsMultipleSelection = false
        panneau.prompt = "Restaurer"
        panneau.message = "Choisissez un dossier « FactuMac … » de sauvegarde. Il sera ajouté comme nouvelle base ; vos bases actuelles ne sont pas modifiées."
        panneau.directoryURL = sauvegardes.dossierChoisi ?? sauvegardes.dossierInterne
        guard panneau.runModal() == .OK, let url = panneau.url else { return nil }
        do {
            let base = try sauvegardes.restaurer(url)
            try bases.ouvrir(base)
            return "La sauvegarde a été restaurée dans la base « \(base.nom) », maintenant ouverte. Vérifiez-la ; l'ancienne base est toujours là (menu Base)."
        } catch {
            return error.localizedDescription
        }
    }

    static func afficher(_ sauvegardes: Sauvegardes) {
        let d = sauvegardes.dossierChoisi ?? sauvegardes.dossierInterne
        try? FileManager.default.createDirectory(at: sauvegardes.dossierInterne, withIntermediateDirectories: true)
        NSWorkspace.shared.open(d)
    }
}

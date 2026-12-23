import AppKit
import SwiftUI

/// Rythme des relances et rappels de macOS, dans Mon entreprise.
struct SectionRappels: View {
    @Bindable var entreprise: Entreprise
    @AppStorage(Rappels.preference) private var actifs = false
    @State private var refuse = false

    var body: some View {
        Section {
            Stepper(value: $entreprise.premiereRelanceJours, in: 1...60) {
                LabeledContent("Première relance", value: jours(entreprise.premiereRelanceJours) + " après l'échéance")
            }
            Stepper(value: $entreprise.intervalleRelanceJours, in: 1...90) {
                LabeledContent("Relances suivantes", value: "tous les " + jours(entreprise.intervalleRelanceJours))
            }
            Toggle("Me le rappeler même quand FactuMac est fermé", isOn: Binding(get: { actifs }, set: { changer($0) }))
            if refuse {
                HStack {
                    Label("macOS bloque les notifications de FactuMac.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Spacer()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        Button("Ouvrir les réglages") { NSWorkspace.shared.open(url) }
                    }
                }
            }
        } header: {
            Text("Relances et rappels")
        } footer: {
            Text("FactuMac te rappelle quand une facture est à relancer ou qu'une facture récurrente est à vérifier, à 9 h. Aucun e-mail ne part tout seul. Le rappel vaut pour toutes tes bases, sauf la démonstration.")
        }
    }

    private func jours(_ n: Int) -> String { "\(n) jour\(n > 1 ? "s" : "")" }

    private func changer(_ voulu: Bool) {
        refuse = false
        guard voulu else {
            actifs = false
            Task { await Rappels.toutRetirer() }
            return
        }
        Task {
            if await Rappels.autoriser() { actifs = true } else { refuse = true }
        }
    }
}

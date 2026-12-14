import SwiftUI
import SwiftData

@main
struct FactuMacApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
        }
        .modelContainer(for: [Entreprise.self, Client.self])
    }
}

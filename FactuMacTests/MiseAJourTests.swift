import Foundation
import Testing
@testable import FactuMac

struct MiseAJourTests {
    @Test func lesPreversionsOuvrentLeCanalBeta() {
        #expect(MiseAJour.canaux(preversions: true) == ["beta"])
        #expect(MiseAJour.canaux(preversions: false).isEmpty)
    }

    @Test func leFluxDeMisesAJourEstDeclare() throws {
        let flux = try #require(Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        #expect(flux.hasPrefix("https://"))
        #expect(Bundle.main.object(forInfoDictionaryKey: "SUEnableInstallerLauncherService") as? Bool == true)
    }
}

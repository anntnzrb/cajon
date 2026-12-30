import CajonProtocol
import Foundation
import Testing

@testable import CajonMac

/// The texts. `window-tests` draws them, because that needs a desktop session.
struct PermissionTests {
    @Test func theStepsAppearOnlyWhenThePermissionIsMissing() {
        #expect(PermissionHelp.needed(for: [], app: nil) == nil)
        #expect(PermissionHelp.needed(for: [.stageManager], app: nil) == nil)
        #expect(PermissionHelp.needed(for: [.stageManager, .noPermission], app: nil) != nil)
    }

    @Test func theStepsSayWhereThisCopyIs() throws {
        let help = PermissionHelp.missing(
            hasSwitch: false,
            place: PermissionHelp.place(of: NSHomeDirectory() + "/Applications/cajon.app"))
        #expect(help.steps.contains { $0.contains("of your home folder") })
        #expect(help.steps.contains { $0.contains("Override System Protections, not Choose Apps") })
    }

    /// Before macOS 27.3, the question of macOS adds cajon to the list with its switch off.
    @Test func aGoodEntryIsNotCalledOld() {
        let place = PermissionHelp.place(of: nil)
        #expect(
            PermissionHelp.missing(hasSwitch: true, place: place).note
                .hasPrefix("Is cajon turned on already?"))
        #expect(
            PermissionHelp.missing(hasSwitch: false, place: place).note
                .hasPrefix("Is cajon in the list already?"))
    }

    /// The bigger button of macOS allows only some apps.
    @Test func onlySomeAppsHasItsOwnSteps() throws {
        let problem = Diagnosis.Problem.appsNotAllowed(["Mail"])
        let help = try #require(PermissionHelp.needed(for: [problem], app: nil))
        #expect(help == .incomplete(problem.message))
        #expect(help.text.contains("Mail"))
    }

    @Test func aTemporaryCopyIsRecognized() {
        #expect(
            Installation.isTemporary(
                "/private/var/folders/x/T/AppTranslocation/1A2B/d/cajon.app"))
        #expect(!Installation.isTemporary("/Applications/cajon.app"))
        #expect(!Installation.isTemporary("/Users/me/Applications/cajon.app"))
    }
}

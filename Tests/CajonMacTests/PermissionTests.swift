import AppKit
import CajonProtocol
import Testing

@testable import CajonMac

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

    @Test(arguments: [
        PermissionHelp.missing(
            hasSwitch: true, place: PermissionHelp.place(of: "/Applications/cajon.app")),
        .missing(hasSwitch: false, place: PermissionHelp.place(of: "/Applications/cajon.app")),
        .incomplete("macOS does not let cajon control: Mail, Notes."),
    ])
    func everyTextFitsAndTheButtonsWork(_ help: PermissionHelp) throws {
        var chosen: [String] = []
        let view = PermissionWindow.view(
            help, open: { chosen.append("open") }, later: { chosen.append("later") })
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for label in all(view).compactMap({ $0 as? NSTextField }) {
            #expect(label.frame.height >= label.intrinsicContentSize.height, "\(label.stringValue)")
        }
        for button in all(view).compactMap({ $0 as? NSButton }) { button.performClick(nil) }
        #expect(chosen.sorted() == ["later", "open"])
    }

    @Test func aTemporaryCopyIsRecognized() {
        #expect(
            Installation.isTemporary(
                "/private/var/folders/x/T/AppTranslocation/1A2B/d/cajon.app"))
        #expect(!Installation.isTemporary("/Applications/cajon.app"))
        #expect(!Installation.isTemporary("/Users/me/Applications/cajon.app"))
    }
}

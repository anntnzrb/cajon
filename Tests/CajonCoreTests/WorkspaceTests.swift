import Testing

@testable import CajonCore

struct WorkspaceTests {
    @Test(arguments: ["0", "9", "10", "web", "client-a", String(repeating: "a", count: 32)])
    func acceptsNames(_ name: String) {
        #expect(Workspace(name)?.name == name)
    }

    @Test(arguments: [
        "", "previous", "--window", "Web", "a b", "a_b", "ñ", String(repeating: "a", count: 33),
    ])
    func refusesNames(_ name: String) {
        #expect(Workspace(name) == nil)
    }

    @Test func theStandardSettingsUseValidNames() {
        let settings = Settings.standard
        for workspace in [settings.initialWorkspace] + settings.rules.values {
            #expect(Workspace(workspace.name) == workspace)
        }
    }

    @Test func numbersAreInOrderBeforeWords() {
        let names = ["web", "10", "2", "mail", "0"].compactMap { Workspace($0) }
        #expect(names.sorted().map(\.name) == ["0", "2", "10", "mail", "web"])
    }
}

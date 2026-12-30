import Testing

@testable import CajonCore

struct SettingsTests {
    @Test(arguments: [
        ("option+1", "option+1"), ("shift+option+1", "option+shift+1"),
        ("command+shift+option+control+tab", "control+option+shift+command+tab"),
        ("f5", "f5"), ("shift+f5", "shift+f5"),
    ])
    func readsAShortcut(_ text: String, _ name: String) {
        #expect(Shortcut(text)?.name == name)
    }

    @Test(arguments: [
        "", "a", "shift+a", "option", "option+", "+a", "option++a", "option+option+a",
        "Option+a", "alt+a", "option+ñ", "option+ab", "option+f21",
    ])
    func refusesAShortcut(_ text: String) {
        #expect(Shortcut(text) == nil)
    }

    @Test(arguments: ["", "a b", "a/b", "--remove", "ñ"])
    func refusesAnApp(_ text: String) {
        #expect(AppID(text) == nil)
    }

    @Test func theStandardShortcutsAreComplete() {
        let shortcuts = Settings.standard.shortcuts
        #expect(shortcuts.count == 23)
        for shortcut in shortcuts.keys { #expect(Shortcut(shortcut.name) == shortcut) }
    }

    @Test func aChangeAddsReplacesAndRemoves() throws {
        var settings = Settings.standard
        let app = try #require(AppID("test.app"))
        let shortcut = try #require(Shortcut("option+1"))
        settings.apply(.rule(app, Workspace(known: "web")))
        settings.apply(.shortcut(shortcut, .previous))
        #expect(settings.rules["test.app"]?.name == "web")
        #expect(settings.shortcuts[shortcut] == Binding.command(.previous))
        settings.apply(.rule(app, nil))
        settings.apply(.shortcut(shortcut, nil))
        #expect(settings.rules == Settings.standard.rules)
        #expect(settings.shortcuts.count == 22)
    }
}

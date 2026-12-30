import CajonClient
import CajonCore
import CajonProtocol
import Foundation
import Testing

struct TextTests {
    private func text(_ line: String, _ reply: some Encodable) throws -> String {
        try Text.reply(JSON.line(reply), to: Request(line))
    }

    private func window(
        _ id: UInt32, _ app: String, _ title: String, _ workspace: String, focused: Bool = false,
        parked: Bool = false, setAside: Bool = false
    ) -> StateReport.WindowReport {
        .init(
            id: id, appId: "test.\(app)", app: app, title: title, pid: 1, workspace: workspace,
            display: "x", focused: focused, parked: parked, setAside: setAside, frame: nil)
    }

    private func display(
        _ name: String, _ workspace: String, _ width: Double, _ height: Double, main: Bool = false
    ) -> StateReport.DisplayReport {
        let frame = WindowFrame(Frame(x: 0, y: 0, width: width, height: height))
        return .init(
            id: name, name: name, main: main, workspace: workspace, frame: frame, usable: frame)
    }

    private func report(
        _ windows: [StateReport.WindowReport], displays: [StateReport.DisplayReport]? = nil
    ) -> StateReport {
        let displays = displays ?? [display("Laptop", "1", 1470, 956, main: true)]
        return StateReport(
            active: "1", previous: nil, focused: nil,
            workspaces: ["1", "10", "web"].map { name in
                .init(
                    name: name, display: nil, visible: displays.contains { $0.workspace == name },
                    active: name == "1", windows: [])
            }, displays: displays, windows: windows)
    }

    @Test func aStateIsATableByWorkspace() throws {
        let windows = [
            window(12, "web", "Docs", "web", parked: true),
            window(6011, "mail", "Inbox", "1", focused: true),
            window(7, "chat", "", "1"), window(8, "chat", "Old", "web", setAside: true),
        ]
        #expect(
            try text("state", report(windows)) == """
                Workspace 1 is on screen.

                DISPLAY  WORKSPACE  SIZE
                Laptop   1          1470 x 956, main

                ID    WORKSPACE  STATE      APP   APP ID     TITLE
                6011  1          focused    mail  test.mail  Inbox
                7     1          visible    chat  test.chat\("  ")
                12    web        parked     web   test.web   Docs
                8     web        set aside  chat  test.chat  Old
                """)
        #expect(try text("state", report([])).hasSuffix("No windows."))
    }

    @Test func aStateNamesTheWorkspaceOfEachDisplay() throws {
        let displays = [
            display("Monitor", "1", 2560, 1440, main: true), display("Laptop", "10", 1470, 956),
        ]
        #expect(
            try text("state", report([], displays: displays)) == """
                Workspace 1 has the keyboard. Also on screen: 10.

                DISPLAY  WORKSPACE  SIZE
                Monitor  1          2560 x 1440, main
                Laptop   10         1470 x 956

                No windows.
                """)
    }

    /// A page can choose its title, and a terminal obeys these characters.
    @Test func aTitleCannotControlTheTerminal() throws {
        let title = "a\u{1B}[2J\nb\u{202E}c \u{1F469}\u{200D}\u{1F4BB}"
        let text = try text("state", report([window(1, "\u{200E}chat", title, "1")]))
        #expect(text.hasSuffix("  chat  test.chat  a[2Jbc \u{1F469}\u{200D}\u{1F4BB}"))
    }

    @Test(arguments: ["workspace web", "send web", "focus 1"])
    func aCommandThatWorkedSaysNothing(_ line: String) throws {
        #expect(try text(line, report([])).isEmpty)
    }

    @Test func aChangeSaysWhatItDid() throws {
        let file = "/tmp/settings.json"
        let kept = SettingsReport(.standard, unsaved: nil, file: file)
        #expect(try text("rule a.b web", kept) == "New windows of a.b open in workspace web.")
        #expect(try text("rule a.b --remove", kept) == "a.b has no rule.")
        #expect(try text("bind option+b send web", kept) == "option+b runs `send web`.")
        #expect(
            try text("bind option+b --remove", kept) == "option+b is not a shortcut of cajon.")
        for reason in SettingsReport.Unsaved.allCases {
            let lost = SettingsReport(.standard, unsaved: reason, file: file)
            let lines = try text("rule a.b web", lost).split(separator: "\n")
            #expect(lines.count == 2)
            #expect(lines[0] == "New windows of a.b open in workspace web.")
            #expect(lines[1].contains("until cajon restarts or reloads"))
        }
        let declared = try text(
            "rule a.b web", SettingsReport(.standard, unsaved: .declared, file: file))
        #expect(declared.contains("Nix module or `--settings`"))
        #expect(declared.contains("Change them there"))
        let comments = try text(
            "rule a.b web", SettingsReport(.standard, unsaved: .comments, file: file))
        #expect(comments.contains("comments"))
        #expect(comments.contains("cajon reload"))
        let edited = try text(
            "rule a.b web", SettingsReport(.standard, unsaved: .edited, file: file))
        #expect(edited.contains("changed since cajon read it"))
        #expect(edited.contains("cajon reload"))
        let readOnly = try text(
            "rule a.b web", SettingsReport(.standard, unsaved: .readOnly, file: file))
        #expect(readOnly.contains("cannot write /tmp/settings.json"))
        let fromInit = try text(
            "rule a.b web", SettingsReport(.standard, unsaved: .`init`, file: file))
        #expect(fromInit.contains("`init` made it"))
        #expect(fromInit.contains("settings file"))
    }

    @Test func aReloadSaysHowMuchItRead() throws {
        #expect(
            try text("reload", SettingsReport(.standard, unsaved: nil, file: "/tmp/settings.json"))
                == "Read the settings again: 0 rules and 23 shortcuts.")
    }

    @Test func settingsAreTwoLists() throws {
        let file =
            FileManager.default.homeDirectoryForCurrentUser.path + "/.config/cajon/settings.json"
        let text = try text("settings", SettingsReport(.standard, unsaved: nil, file: file))
        #expect(text.hasPrefix("Rules:\n  none\n\nShortcuts:\n  option+0            workspace 0\n"))
        #expect(text.contains("  option+tab          workspace previous\n"))
        #expect(text.hasSuffix("Settings file: ~/.config/cajon/settings.json"))
        #expect(!text.contains("Update checks"))
        #expect(!text.contains("until cajon restarts"))
    }

    @Test func settingsSayWhyAChangeDoesNotStay() throws {
        let file = "/tmp/settings.json"
        for reason in [SettingsReport.Unsaved.declared, .comments, .edited, .readOnly] {
            let report = SettingsReport(.standard, unsaved: reason, file: file)
            let changed = try text("rule a.b web", report)
            let settings = try text("settings", report)
            let sentence = changed.split(separator: "\n")[1]
            #expect(settings.contains(sentence))
            #expect(settings.contains("Settings file: /tmp/settings.json"))
        }
        let fromInit = SettingsReport(.standard, unsaved: .`init`, file: file)
        #expect(!(try text("settings", fromInit)).contains("until cajon restarts"))
    }

    @Test func settingsSayWhenUpdatesAreOff() throws {
        var settings = Settings.standard
        settings.checksForUpdates = false
        let report = SettingsReport(settings, unsaved: nil, file: "/tmp/settings.json")
        let text = try text("settings", report)
        #expect(text.contains("Update checks are off"))
        #expect(text.contains("`check_updates`"))
    }

    @Test func diagnosticsPrintTheTextAsItIs() throws {
        let markdown = "# cajon 0.2.0 (1b30a04)\n\n## Problems\n\nNone.\n"
        #expect(try text("diagnostics", DiagnosticsReport(text: markdown)) == markdown)
        let unsafe = DiagnosticsReport(text: "a\u{1B}[2J\nb\u{202E}c")
        #expect(try text("diagnostics", unsafe) == "a[2J\nbc")
    }

    @Test func aDiagnosisSaysHowToFixIt() throws {
        func diagnosis(
            _ status: String, _ problems: [Diagnosis.Problem], _ windows: Int, displays: Int = 1,
            settingsFile: String? = nil
        ) -> Diagnosis {
            Diagnosis(
                ok: problems.isEmpty, status: status, problems: problems, windows: windows,
                displays: displays, lastCrash: nil, settingsFile: settingsFile)
        }
        #expect(
            try text("doctor", diagnosis("managing", [], 1)) == "cajon works. It manages 1 window.")
        #expect(
            try text("doctor", diagnosis("managing", [], 5, displays: 2))
                == "cajon works. It manages 5 windows on 2 displays.")
        #expect(
            try text("doctor", diagnosis("managing", [.stageManager], 7)) == """
                Stage Manager is on, and it moves the same windows as cajon.
                  Fix: Turn it off in System Settings, Desktop & Dock.

                cajon manages 7 windows.
                """)
        #expect(
            try text("doctor", diagnosis("stopped", [.notRunning], 0)) == """
                cajon is not running.
                  Fix: Open cajon.app, or run `open -a cajon`.
                """)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(
            try text(
                "doctor",
                diagnosis(
                    "managing", [], 1, settingsFile: home + "/.config/cajon/settings.json"))
                    == """
                    cajon works. It manages 1 window.
                    Settings: ~/.config/cajon/settings.json
                    """)
        #expect(
            try text("doctor", diagnosis("managing", [], 1, settingsFile: "/tmp/settings.json"))
                == """
                cajon works. It manages 1 window.
                Settings: /tmp/settings.json
                """)
    }

    @Test func anEventIsOneLineAndItsCalls() throws {
        let call = CallRecord(call: "move", window: 7, pid: 1, result: "ok", ms: 0.8)
        let entry = Entry(
            seq: 1, time: Date(timeIntervalSince1970: 0), cause: "client", trigger: "send web",
            result: "ok", ms: 21.4, active: "1", previous: nil, focused: nil, displays: nil,
            actions: ["park 7"],
            calls: [call])
        let lines = try text("events", entry).split(separator: "\n")
        #expect(
            lines.first?.hasSuffix("  client    send web  (workspace 1, 21.4 ms)  park 7") == true)
        #expect(lines.dropFirst() == ["    move  window 7  ok  0.8 ms"])
        #expect(try text("events", report([])) == "Workspace 1 is on screen.")
    }
}

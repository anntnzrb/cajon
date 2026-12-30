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
            focused: focused, parked: parked, setAside: setAside, frame: nil)
    }

    private func report(_ windows: [StateReport.WindowReport]) -> StateReport {
        StateReport(
            active: "1", previous: nil, focused: nil, workspaces: ["1", "web"],
            displays: [
                .init(id: "x", frame: WindowFrame(Frame(x: 0, y: 0, width: 1470, height: 956)))
            ], windows: windows)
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
                Displays: 1470 x 956

                ID    WORKSPACE  STATE      APP   APP ID     TITLE
                6011  1          focused    mail  test.mail  Inbox
                7     1          visible    chat  test.chat\("  ")
                12    web        parked     web   test.web   Docs
                8     web        set aside  chat  test.chat  Old
                """)
        #expect(try text("state", report([])).hasSuffix("No windows."))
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
        let kept = SettingsReport(.standard, persistent: true)
        #expect(try text("rule a.b web", kept) == "New windows of a.b open in workspace web.")
        #expect(try text("rule a.b --remove", kept) == "a.b has no rule.")
        #expect(try text("bind option+b send web", kept) == "option+b runs `send web`.")
        #expect(
            try text("bind option+b --remove", kept) == "option+b is not a shortcut of cajon.")
        let lost = SettingsReport(.standard, persistent: false)
        #expect(try text("rule a.b web", lost).contains("until cajon restarts"))
    }

    @Test func settingsAreTwoLists() throws {
        let text = try text("settings", SettingsReport(.standard, persistent: true))
        #expect(text.hasPrefix("Rules:\n  none\n\nShortcuts:\n  option+0        workspace 0\n"))
        #expect(text.hasSuffix("  option+tab      workspace previous"))
    }

    @Test func aDiagnosisSaysHowToFixIt() throws {
        func diagnosis(_ status: String, _ problems: [Diagnosis.Problem], _ windows: Int)
            -> Diagnosis
        {
            Diagnosis(
                ok: problems.isEmpty, status: status, problems: problems, windows: windows,
                lastCrash: nil)
        }
        #expect(
            try text("doctor", diagnosis("managing", [], 1)) == "cajon works. It manages 1 window.")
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
    }

    @Test func anEventIsOneLineAndItsCalls() throws {
        let call = CallRecord(call: "move", window: 7, pid: 1, result: "ok", ms: 0.8)
        let entry = Entry(
            seq: 1, time: Date(timeIntervalSince1970: 0), cause: "client", trigger: "send web",
            result: "ok", ms: 21.4, active: "1", previous: nil, focused: nil, actions: ["park 7"],
            calls: [call])
        let lines = try text("events", entry).split(separator: "\n")
        #expect(
            lines.first?.hasSuffix("  client    send web  (workspace 1, 21.4 ms)  park 7") == true)
        #expect(lines.dropFirst() == ["    move  window 7  ok  0.8 ms"])
        #expect(try text("events", report([])) == "Workspace 1 is on screen.")
    }
}

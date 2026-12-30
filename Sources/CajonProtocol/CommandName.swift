/// Every command of the program, in the order of the help.
///
/// The help and `docs/cli.md` come from this list. The compiler asks for the text of a new command,
/// and `DocumentationTests` asks for its documentation.
package enum CommandName: String, CaseIterable, Sendable {
    case state, workspace, send, focus, events
    case settings, rule, bind, reload
    case checkSettings = "check-settings"
    case doctor, diagnostics, guide, api, run, unregister

    /// One way to write a command, without the name of the program.
    package struct Form: Sendable {
        package let usage: String
        package let summary: String

        init(_ usage: String, _ summary: String) {
            self.usage = usage
            self.summary = summary
        }
    }

    /// `<word>` is a value, and `[words]` are optional.
    package var forms: [Form] {
        switch self {
        case .state: [Form("state", "show the workspaces, the windows, and the displays")]
        case .workspace:
            [
                Form("workspace <name>", "open a workspace"),
                Form("workspace previous", "open the workspace that was open before"),
            ]
        case .send:
            [
                Form(
                    "send <name> [--window <id>]",
                    "send a window, or the focused one, to a workspace")
            ]
        case .focus: [Form("focus <id>", "focus a window, and open its workspace")]
        case .events:
            [
                Form("events [--debug]", "follow the changes until stopped"),
                Form("events --last <n> [--debug]", "print only the last changes"),
            ]
        case .settings: [Form("settings", "show the rules and the shortcuts")]
        case .rule:
            [
                Form(
                    "rule <app-id> <workspace>",
                    "choose the workspace for the new windows of an app"
                ),
                Form("rule <app-id> --remove", "remove that choice"),
            ]
        case .bind:
            [
                Form("bind <shortcut> <command>", "choose what a shortcut does, such as option+b"),
                Form("bind <shortcut> --remove", "remove a shortcut"),
            ]
        case .reload: [Form("reload", "read the settings file again, and start `init` again")]
        case .checkSettings: [Form("check-settings <file>", "check a file with settings")]
        case .doctor: [Form("doctor", "say what is wrong and how to fix it")]
        case .diagnostics:
            [Form("diagnostics", "print everything that helps to find a bug")]
        case .guide: [Form("guide", "explain to an agent how to use it, with examples")]
        case .run:
            [Form("run [--settings <file>] [--init <file>]", "manage windows until told to quit")]
        case .api:
            [
                Form(
                    "api <operation> [--data <json>] [--param <name>=<value>]",
                    "call the HTTP API. `api openapi` describes it"),
                Form(
                    "api <method> <path> [--data <json>] [--param <name>=<value>]",
                    "the same, by method and path"),
            ]
        case .unregister:
            [
                Form(
                    "unregister",
                    "remove the login item and the permission, before you delete the app")
            ]
        }
    }

    /// Whether `--json` changes what the command prints. `api` always prints JSON.
    package var takesJSON: Bool {
        switch self {
        case .state, .workspace, .send, .focus, .events, .settings, .rule, .bind, .reload, .doctor,
            .diagnostics:
            true
        case .run, .checkSettings, .guide, .unregister, .api: false
        }
    }

    /// The words that print the help, and the ones that print the version.
    package static let helpWords = ["-h", "--help", "help"]
    package static let versionWords = ["-V", "--version", "version"]

    /// What `cajon --help` prints.
    package static let help = """
        cajon \(Installation.version), workspaces for macOS.

        usage: cajon <command>

        \(lines(allCases.flatMap(\.forms)))

          --json                       print a reply as JSON, for scripts and agents
          <command> --help             explain one command
          -h, --help                   show this help
          -V, --version                print the version

        It exits with 0 when it worked, with 1 when it was refused, and with 2 when the command was
        not valid.

        The manual: \(Installation.page("docs/manual.md"))
        Report a bug: https://github.com/anntnzrb/cajon/issues
        """

    /// What `cajon <command> --help` prints.
    package var help: String {
        """
        usage:

        \(Self.lines(forms.map { Form("cajon \($0.usage)", $0.summary) }, column: 35))\(takesJSON ? "\n\n  --json                             print the reply as JSON" : "")

        More: \(Installation.page("docs/cli.md"))#cajon-\(rawValue)
        """
    }

    private static func lines(_ forms: [Form], column: Int = 29) -> String {
        forms.map { line($0, column) }.joined(separator: "\n")
    }

    private static func line(_ form: Form, _ column: Int) -> String {
        let gap = column - form.usage.count
        let space =
            gap > 1
            ? String(repeating: " ", count: gap) : "\n" + String(repeating: " ", count: column + 2)
        return "  " + form.usage + space + form.summary
    }
}

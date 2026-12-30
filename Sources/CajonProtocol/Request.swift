package import CajonCore

/// What a client asks of the running manager.
package enum Request: Equatable, Sendable {
    case state
    case doctor
    /// Follow the changes, or print only the last ones from the journal.
    case events(last: Int?, debug: Bool)
    case command(Command)
    /// The rules and the shortcuts.
    case settings
    case change(Change)
    /// Read the settings file again.
    case reload
    /// Everything that helps to find a bug.
    case diagnostics
    /// The description of the HTTP operations.
    case openapi

    /// Reads the words of a command such as `send web --window 6011`.
    package init(_ line: String) throws(RequestError) {
        let words = line.split(separator: " ").map(String.init)
        switch (words.first.flatMap(CommandName.init), words.dropFirst()) {
        case (.state, []): self = .state
        case (.doctor, []): self = .doctor
        case (.diagnostics, []): self = .diagnostics
        case (.events, let options): self = try Request.events(options)
        case (.workspace, ["previous"]): self = .command(.previous)
        case (.workspace, let rest) where rest.count == 1:
            self = .command(.workspace(try Request.workspace(rest.first)))
        case (.send, let rest) where rest.count == 1:
            self = .command(.send(try Request.workspace(rest.first), nil))
        case (.send, let rest) where rest.count == 3 && rest.dropFirst().first == "--window":
            self = .command(
                .send(try Request.workspace(rest.first), try Request.window(rest.last)))
        case (.focus, let rest) where rest.count == 1:
            self = .command(.focus(try Request.window(rest.first)))
        case (.settings, []): self = .settings
        case (.reload, []): self = .reload
        case (.rule, let rest) where rest.count == 2:
            let workspace =
                rest.last == "--remove" ? nil : try Request.workspace(rest.last)
            self = .change(.rule(try Request.app(rest.first), workspace))
        case (.bind, let rest) where rest.count >= 2:
            let words = rest.dropFirst()
            let command =
                words == ["--remove"] ? nil : try Request.bound(words.joined(separator: " "))
            self = .change(.shortcut(try Request.shortcut(rest.first), command))
        default: throw .badCommand
        }
    }

    /// The words of the command. The journal records them.
    package var line: String {
        switch self {
        case .state: "state"
        case .doctor: "doctor"
        case .diagnostics: "diagnostics"
        case .openapi: "api openapi"
        case .settings: "settings"
        case .reload: "reload"
        case .change(.rule(let app, let workspace)):
            "rule \(app.name) \(workspace?.name ?? "--remove")"
        case .change(.shortcut(let shortcut, let command)):
            "bind \(shortcut.name) \(command.map { Request.command($0).line } ?? "--remove")"
        case .events(let last, let debug):
            "events" + (last.map { " --last \($0)" } ?? "") + (debug ? " --debug" : "")
        case .command(.previous): "workspace previous"
        case .command(.workspace(let workspace)): "workspace \(workspace.name)"
        case .command(.send(let workspace, let window)):
            "send \(workspace.name)" + (window.map { " --window \($0.rawValue)" } ?? "")
        case .command(.focus(let window)): "focus \(window.rawValue)"
        }
    }

    private static func events(_ options: ArraySlice<String>) throws(RequestError) -> Request {
        var last: Int?
        var debug = false
        var rest = options
        while let option = rest.popFirst() {
            switch option {
            case "--debug":
                debug = true
            case "--last":
                guard let count = rest.popFirst().flatMap({ Int($0) }), count >= 0 else {
                    throw .badCommand
                }
                last = count
            default:
                throw .badCommand
            }
        }
        return .events(last: last, debug: debug)
    }

    private static func workspace(_ word: String?) throws(RequestError) -> Workspace {
        guard let workspace = word.flatMap({ Workspace($0) }) else { throw .invalidWorkspace }
        return workspace
    }

    static func app(_ word: String?) throws(RequestError) -> AppID {
        guard let app = word.flatMap({ AppID($0) }) else { throw .invalidApp }
        return app
    }

    static func shortcut(_ word: String?) throws(RequestError) -> Shortcut {
        guard let shortcut = word.flatMap({ Shortcut($0) }) else { throw .invalidShortcut }
        return shortcut
    }

    /// The start of a shortcut that starts a program.
    private static let program = "run"

    /// What a shortcut in the settings file does.
    static func binding(_ line: String) throws(RequestError) -> Binding {
        let words = line.drop(while: \.isWhitespace)
        guard words == program || words.hasPrefix(program + " ") else {
            return .command(try bound(line))
        }
        let text = words.dropFirst(Self.program.count).drop(while: \.isWhitespace)
        // The shell would see the end of the text there.
        guard !text.isEmpty, !text.contains("\0") else { throw .badCommand }
        return .program(String(text))
    }

    package static func line(of binding: Binding) -> String {
        switch binding {
        case .command(let command): Request.command(command).line
        case .program(let line): program + " " + line
        }
    }

    /// The command of a shortcut from a client. It must change the windows, so `state` is refused.
    ///
    /// A client cannot make a shortcut start a program. Otherwise any program that reaches the
    /// socket could leave one behind.
    static func bound(_ line: String) throws(RequestError) -> Command {
        guard line.split(separator: " ").first != "run" else { throw .programNotAllowed }
        guard case .command(let command) = try Request(line) else { throw .badCommand }
        return command
    }

    private static func window(_ word: String?) throws(RequestError) -> WindowID {
        guard let number = word.flatMap({ UInt32($0) }) else { throw .badCommand }
        return WindowID(rawValue: number)
    }
}

/// Why a request could not be read.
package enum RequestError: String, Error, CaseIterable, Sendable {
    case badCommand = "bad_command"
    case badRequest = "bad_request"
    case unknownOperation = "unknown_operation"
    case invalidWorkspace = "invalid_workspace"
    case invalidApp = "invalid_app"
    case invalidShortcut = "invalid_shortcut"
    case programNotAllowed = "program_not_allowed"
}

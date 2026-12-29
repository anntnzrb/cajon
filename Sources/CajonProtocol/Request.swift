package import CajonCore

/// What a client asks of the running manager.
package enum Request: Equatable, Sendable {
    case state
    case doctor
    /// Follow changes, after the last ones from the journal.
    case events(last: Int, debug: Bool)
    case command(Command)
    /// The description of the HTTP operations.
    case openapi

    /// Reads the words of a command such as `send web --window 6011`.
    package init(_ line: String) throws(RequestError) {
        let words = line.split(separator: " ").map(String.init)
        switch (words.first, words.dropFirst()) {
        case ("state", []): self = .state
        case ("doctor", []): self = .doctor
        case ("events", let options): self = try Request.events(options)
        case ("workspace", ["previous"]): self = .command(.previous)
        case ("workspace", let rest) where rest.count == 1:
            self = .command(.workspace(try Request.workspace(rest.first)))
        case ("send", let rest) where rest.count == 1:
            self = .command(.send(try Request.workspace(rest.first), nil))
        case ("send", let rest) where rest.count == 3 && rest.dropFirst().first == "--window":
            self = .command(
                .send(try Request.workspace(rest.first), try Request.window(rest.last)))
        case ("focus", let rest) where rest.count == 1:
            self = .command(.focus(try Request.window(rest.first)))
        default: throw .badCommand
        }
    }

    /// The words of the command. The journal records them.
    package var line: String {
        switch self {
        case .state: "state"
        case .doctor: "doctor"
        case .openapi: "api openapi"
        case .events(let last, let debug): "events --last \(last)" + (debug ? " --debug" : "")
        case .command(.previous): "workspace previous"
        case .command(.workspace(let workspace)): "workspace \(workspace.name)"
        case .command(.send(let workspace, let window)):
            "send \(workspace.name)" + (window.map { " --window \($0.rawValue)" } ?? "")
        case .command(.focus(let window)): "focus \(window.rawValue)"
        }
    }

    private static func events(_ options: ArraySlice<String>) throws(RequestError) -> Request {
        var last = 0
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

    private static func window(_ word: String?) throws(RequestError) -> WindowID {
        guard let number = word.flatMap({ UInt32($0) }) else { throw .badCommand }
        return WindowID(rawValue: number)
    }
}

/// Why a request could not be read.
package enum RequestError: String, Error, Equatable, Sendable {
    case badCommand = "bad_command"
    case badRequest = "bad_request"
    case unknownOperation = "unknown_operation"
    case invalidWorkspace = "invalid_workspace"
}

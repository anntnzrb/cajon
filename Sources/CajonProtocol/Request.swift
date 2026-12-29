package import CajonCore

/// One line that a client sends to the running manager.
package enum Request: Equatable, Sendable {
    case state
    case doctor
    /// Follow changes, after the last ones from the journal.
    case events(last: Int, debug: Bool)
    case command(Command)

    /// Reads a line such as `send web --window 6011`.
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

/// Why a line could not be read.
package enum RequestError: String, Error, Equatable, Sendable {
    case badCommand = "bad_command"
    case invalidWorkspace = "invalid_workspace"
}

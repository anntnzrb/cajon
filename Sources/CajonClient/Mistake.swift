import CajonCore
package import CajonProtocol

/// What is wrong with a command, for the person or the agent who wrote it.
///
/// Like other command lines, it names the wrong word, suggests a similar one, and shows the usage.
/// It never runs the suggestion.
package struct Mistake: Equatable {
    package let message: String
    /// The ways to write the command. Empty when they do not help.
    package let usage: [String]

    /// On several lines, for a terminal.
    package var text: String {
        ([message] + (usage.isEmpty ? [] : ["", "usage:"] + usage.map { "  \($0)" }))
            .joined(separator: "\n")
    }

    /// On one line, for JSON.
    package var line: String {
        guard !usage.isEmpty else { return message }
        return "\(message) Usage: \(usage.map { "`\($0)`" }.joined(separator: " or "))."
    }

    /// - Parameter arguments: What the parser refused with this error.
    package init(_ error: RequestError, in arguments: [String]) {
        let words = arguments.filter { $0 != "--json" }
        guard let name = words.first else {
            self.init("A command is missing.", ["cajon <command>"])
            return
        }
        if (CommandName.helpWords + CommandName.versionWords).contains(name) {
            let extra = words.dropFirst(name == "help" ? 2 : 1).first ?? "--json"
            self.init("'\(name)' does not take '\(extra)'.")
            return
        }
        guard let command = CommandName(rawValue: name) else {
            let kind = name.hasPrefix("-") ? "option" : "command"
            // A short option is one letter away from every other one.
            let known =
                CommandName.allCases.map(\.rawValue)
                + (CommandName.helpWords + CommandName.versionWords).filter { $0.count > 2 } + [
                    "--json"
                ]
            let hint = Self.suggestion(for: name, from: known) ?? "Run `cajon --help`."
            self.init("There is no \(kind) '\(name)'. \(hint)")
            return
        }
        guard error == .badCommand else {
            let rest = Array(words.dropFirst())
            let word = Self.word(error, command, rest).map { "'\($0)' is not valid. " } ?? ""
            self.init(word + Refusal(error.rawValue).message)
            return
        }
        let rest = Array(words.dropFirst())
        let message =
            arguments.count > words.count && !command.takesJSON && command != .api
            ? "'\(name)' does not take '--json'." : Self.problem(command, rest)
        self.init(message, command.forms.map { "cajon \($0.usage)" })
    }

    private init(_ message: String, _ usage: [String] = []) {
        self.message = message
        self.usage = usage
    }

    /// The word that the error is about.
    private static func word(
        _ error: RequestError, _ command: CommandName, _ rest: [String]
    ) -> String? {
        switch (error, command) {
        // The message of the refusal already says what to do.
        case (.programNotAllowed, _): nil
        case (.invalidWorkspace, .rule): rest.last
        case (.invalidWorkspace, .bind):
            rest.dropFirst().joined(separator: " ").split(separator: " ").dropFirst().first
                .map(String.init)
        default: rest.first
        }
    }

    private static func problem(_ command: CommandName, _ rest: [String]) -> String {
        let name = command.rawValue
        // Such as `--window <id>`, or `--debug` without a value.
        let options = command.forms.map(\.usage).joined(separator: " ")
            .matches(of: /(--[a-z]+)(?: (<[^\]]+>))?/)
            .reduce(into: [String: String]()) { $0[String($1.1)] = $1.2.map(String.init) ?? "" }
        var values: [String] = []
        var remaining = rest[...]
        while let word = remaining.popFirst() {
            guard word.hasPrefix("--") else {
                values.append(word)
                continue
            }
            guard let value = options[word] else {
                let shared = command.takesJSON ? ["--help", "--json"] : ["--help"]
                let hint = suggestion(for: word, from: options.keys.sorted() + shared)
                return "'\(name)' has no option '\(word)'." + (hint.map { " \($0)" } ?? "")
            }
            guard !value.isEmpty else { continue }
            guard let next = remaining.popFirst() else { return "'\(word)' needs \(value)." }
            if value == "<id>", UInt32(next) == nil { return notAWindow(next) }
            if value == "<n>", Int(next).map({ $0 >= 0 }) != true {
                return "'\(next)' is not a number."
            }
        }
        if let spaced = values.first(where: { $0.isEmpty || $0.contains(where: \.isWhitespace) }),
            command != .bind
        {
            return "'\(spaced)' is not one word."
        }
        if command == .bind, values.count > 1 { return bound(Array(values.dropFirst())) }
        if command == .api, values.count == 1 {
            let hint = suggestion(for: values[0], from: Operation.allCases.map(\.rawValue))
            return "There is no operation '\(values[0])'. \(hint ?? "Run `cajon api openapi`.")"
        }
        let forms = command.forms.map { needed($0.usage) }
        if let first = forms.first, values.count < first.count {
            return "'\(name)' needs \(first.joined(separator: " and "))."
        }
        if let most = forms.map(\.count).max(), values.count > most {
            return "'\(name)' does not take '\(values[most])'."
        }
        if command == .focus { return notAWindow(values[0]) }
        return "The arguments of '\(name)' are not valid."
    }

    /// The commands that a shortcut from a client can run.
    private static let boundCommands = "A shortcut runs `workspace`, `send`, or `focus`."

    /// Why a shortcut cannot run a command.
    private static func bound(_ words: [String]) -> String {
        let words = words.joined(separator: " ").split(separator: " ").map(String.init)
        if let command = words.first.flatMap(CommandName.init),
            [.workspace, .send, .focus].contains(command)
        {
            return problem(command, Array(words.dropFirst()))
        }
        return "'\(words.joined(separator: " "))' is not valid. \(boundCommands)"
    }

    private static func notAWindow(_ word: String) -> String {
        "'\(word)' is not the number of a window. `cajon state` shows them."
    }

    /// The values that a form needs, without the command and its options.
    private static func needed(_ usage: String) -> [String] {
        usage.replacing(/\ \[.*\]/, with: "").split(separator: " ").dropFirst().map(String.init)
            .filter { !$0.hasPrefix("--") }
    }

    /// The names that are close to a word, or start with it. gh and other programs built with Cobra
    /// use the same rule.
    private static func suggestion(for word: String, from names: [String]) -> String? {
        let close = names.filter {
            distance(word.lowercased(), $0) <= 2
                || (!word.isEmpty && $0.hasPrefix(word.lowercased()))
        }
        guard !close.isEmpty else { return nil }
        return "Did you mean \(close.map { "'\($0)'" }.joined(separator: " or "))?"
    }

    /// How many letters to add, remove, or replace.
    private static func distance(_ left: String, _ right: String) -> Int {
        let right = Array(right)
        var row = Array(0...right.count)
        for (i, a) in left.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, b) in right.enumerated() {
                let cost = min(diagonal + (a == b ? 0 : 1), row[j] + 1, row[j + 1] + 1)
                diagonal = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[right.count]
    }
}

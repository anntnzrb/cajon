package import CajonCore
package import Foundation

/// The settings as a person writes them: only what differs from the standard ones.
///
/// The file of the person and the one of a Nix module have the same format. It is JSON5, so it can
/// have comments and a comma after the last entry.
package enum SettingsFile {
    /// Names the entry, so that the person finds it.
    package struct InvalidEntry: Error, CustomStringConvertible {
        let name: String
        let reason: RequestError

        package var description: String {
            let message =
                reason == .badCommand
                ? "A shortcut runs `workspace`, `send`, `focus`, or `run <program>`."
                : Refusal.Reason(rawValue: reason.rawValue)?.message
            return "\"\(name)\" is not valid. \(message ?? "")"
        }
    }

    /// The same app or shortcut in two spellings. Only one of them could apply.
    package struct RepeatedEntry: Error {
        let name: String
    }

    /// A key that no version knows, such as a typing mistake.
    package struct UnknownKey: Error {
        let name: String
    }

    private struct Content: Decodable {
        private struct Key: CodingKey {
            static let rules = Key("rules")
            static let shortcuts = Key("shortcuts")
            static let checkUpdates = Key("check_updates")
            static let all = [rules, shortcuts, checkUpdates]

            let stringValue: String
            var intValue: Int? { nil }
            init(_ name: String) { stringValue = name }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        let rules: [String: String]
        /// `null` removes a standard shortcut.
        let shortcuts: [String: String?]
        let checksForUpdates: Bool?

        static var names: String { Key.all.map { "`\($0.stringValue)`" }.joined(separator: ", ") }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            let known = Set(Key.all.map(\.stringValue))
            if let key = container.allKeys.map(\.stringValue).sorted().first(where: {
                !known.contains($0)
            }) {
                throw UnknownKey(name: key)
            }
            rules = try container.decodeIfPresent([String: String].self, forKey: .rules) ?? [:]
            shortcuts =
                try container.decodeIfPresent([String: String?].self, forKey: .shortcuts) ?? [:]
            checksForUpdates = try container.decodeIfPresent(Bool.self, forKey: .checkUpdates)
        }
    }

    /// Reads and checks the whole file, and adds it to other settings.
    package static func read(_ data: Data, over base: Settings = .standard) throws -> Settings {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        let content = try decoder.decode(Content.self, from: data)
        var settings = base
        var names: Set<String> = []
        // In a fixed order, so the first mistake is always the same one.
        for (name, workspace) in content.rules.sorted(by: { $0.key < $1.key }) {
            let app = try entry(name) { () throws(RequestError) in
                guard let workspace = Workspace(workspace) else { throw .invalidWorkspace }
                let app = try Request.app(name)
                settings.apply(.rule(app, workspace))
                return app
            }
            guard names.insert(app.name).inserted else { throw RepeatedEntry(name: app.name) }
        }
        for (name, line) in content.shortcuts.sorted(by: { $0.key < $1.key }) {
            let shortcut = try entry(name) { () throws(RequestError) in
                let shortcut = try Request.shortcut(name)
                settings.shortcuts[shortcut] = try line.map(Request.binding)
                return shortcut
            }
            guard names.insert(shortcut.name).inserted else {
                throw RepeatedEntry(name: shortcut.name)
            }
        }
        settings.checksForUpdates = content.checksForUpdates ?? base.checksForUpdates
        return settings
    }

    /// What `read` turns into the same settings.
    package static func text(_ settings: Settings, over base: Settings = .standard) -> String {
        let rules = settings.rules.mapValues { quoted($0.name) }
        var shortcuts: [String: String] = [:]
        for (shortcut, binding) in settings.shortcuts where base.shortcuts[shortcut] != binding {
            shortcuts[shortcut.name] = quoted(Request.line(of: binding))
        }
        for shortcut in base.shortcuts.keys where settings.shortcuts[shortcut] == nil {
            shortcuts[shortcut.name] = "null"
        }
        var entries = ["\"rules\": \(object(rules))", "\"shortcuts\": \(object(shortcuts))"]
        if settings.checksForUpdates != base.checksForUpdates {
            entries.append("\"check_updates\": \(settings.checksForUpdates)")
        }
        return "{\n  \(entries.joined(separator: ",\n  "))\n}\n"
    }

    /// Whether the file has nothing that the program would lose when it writes the file again, such
    /// as a comment.
    package static func isPlain(_ data: Data) -> Bool {
        // Without JSON5, the decoder refuses comments.
        (try? JSONDecoder().decode(Content.self, from: data)) != nil
    }

    /// What is wrong with a file, for a person.
    package static func explanation(of error: any Error) -> String {
        switch error {
        case let error as InvalidEntry: error.description
        case let error as RepeatedEntry: "\"\(error.name)\" is there twice."
        case let error as UnknownKey:
            "There is no setting \"\(error.name)\". The settings are \(Content.names)."
        case DecodingError.typeMismatch(_, let context),
            DecodingError.valueNotFound(_, let context):
            context.codingPath.isEmpty
                ? "It is not a JSON object."
                : "\"\(context.codingPath.map(\.stringValue).joined(separator: "."))\" has a value "
                    + "of the wrong type."
        case DecodingError.dataCorrupted(let context):
            "It is not valid JSON. "
                + ((context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey]
                    as? String ?? context.debugDescription)
        default: error.localizedDescription
        }
    }

    private static func entry<T>(
        _ name: String, _ change: () throws(RequestError) -> T
    ) throws(InvalidEntry) -> T {
        do {
            return try change()
        } catch {
            throw InvalidEntry(name: name, reason: error)
        }
    }

    private static func object(_ entries: [String: String]) -> String {
        guard !entries.isEmpty else { return "{}" }
        let lines = entries.sorted { $0.key < $1.key }.map { "    \(quoted($0.key)): \($0.value)" }
        return "{\n\(lines.joined(separator: ",\n"))\n  }"
    }

    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        // Text always encodes.
        return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}

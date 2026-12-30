package import CajonCore
package import Foundation

/// Settings from a file that belongs to someone else, such as a Nix module.
///
/// They are added to the standard ones. Unlike the file of the program, a mistake refuses all of it,
/// because a person wrote it.
package struct DeclaredSettings: Decodable {
    /// Names the entry, so that the person finds it.
    package struct InvalidEntry: Error, CustomStringConvertible {
        let name: String
        let reason: RequestError

        package var description: String {
            let message =
                reason == .badCommand
                ? Request.boundCommands : Refusal.Reason(rawValue: reason.rawValue)?.message
            return "\"\(name)\" is not valid. \(message ?? "")"
        }
    }

    private let rules: [String: String]
    /// `null` removes a standard shortcut.
    private let shortcuts: [String: String?]

    /// Reads and checks a file.
    package static func read(_ file: URL) throws -> Settings {
        try read(Data(contentsOf: file))
    }

    package static func read(_ data: Data) throws -> Settings {
        let declared = try JSON.decoder.decode(Self.self, from: data)
        var settings = Settings.standard
        for (name, workspace) in declared.rules {
            settings.apply(
                try entry(name) { () throws(RequestError) in
                    guard let workspace = Workspace(workspace) else { throw .invalidWorkspace }
                    return .rule(try Request.app(name), workspace)
                })
        }
        for (name, command) in declared.shortcuts {
            settings.apply(
                try entry(name) { () throws(RequestError) in
                    let shortcut = try Request.shortcut(name)
                    guard let command else { return .shortcut(shortcut, nil) }
                    return .shortcut(shortcut, try Request.bound(command))
                })
        }
        return settings
    }

    /// What is wrong with a file, for a person.
    package static func explanation(of error: any Error) -> String {
        switch error {
        case let error as InvalidEntry: error.description
        case DecodingError.keyNotFound(let key, _): "\"\(key.stringValue)\" is missing."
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

    private static func entry(
        _ name: String, _ change: () throws(RequestError) -> Change
    ) throws(InvalidEntry) -> Change {
        do {
            return try change()
        } catch {
            throw InvalidEntry(name: name, reason: error)
        }
    }
}

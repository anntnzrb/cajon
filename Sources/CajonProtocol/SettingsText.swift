package import CajonCore
package import Foundation

/// The rules and the shortcuts as text, for the file and for a reply.
package struct SettingsText: Codable, Equatable {
    package let rules: [String: String]
    /// The command of each shortcut, as a client writes it.
    package let shortcuts: [String: String]

    package init(_ settings: Settings) {
        rules = settings.rules.mapValues(\.name)
        shortcuts = settings.shortcuts.reduce(into: [:]) {
            $0[$1.key.name] = Request.command($1.value).line
        }
    }

    /// Reads the whole file of the program, and names the first mistake.
    package static func read(_ data: Data) throws -> SettingsText {
        // It checks each entry. It also accepts `null`, which this file cannot have.
        _ = try DeclaredSettings.read(data)
        return try JSON.decoder.decode(Self.self, from: data)
    }

    /// The same settings with the rules and the shortcuts of this text. It skips what this version
    /// cannot read, so one bad entry does not lose the others.
    package func applied(to settings: Settings) -> Settings {
        Settings(
            initialWorkspace: settings.initialWorkspace,
            rules: rules.reduce(into: [:]) { rules, entry in
                guard let app = AppID(entry.key) else { return }
                rules[app.name] = Workspace(entry.value)
            },
            shortcuts: shortcuts.reduce(into: [:]) { shortcuts, entry in
                guard let shortcut = Shortcut(entry.key),
                    case .command(let command) = try? Request(entry.value)
                else { return }
                shortcuts[shortcut] = command
            })
    }
}

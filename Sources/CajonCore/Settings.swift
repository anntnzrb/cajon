/// What a shortcut does.
public enum Binding: Equatable, Sendable {
    /// Change the windows.
    case command(Command)
    /// Start a program, with a line for the shell. Only the settings file can say this.
    case program(String)
}

/// The rules and the shortcuts. A client can change them while the program runs.
public struct Settings: Equatable, Sendable {
    /// The workspace that is active when the manager starts for the first time.
    public var initialWorkspace: Workspace
    /// The workspace for the new windows of each app, by bundle ID in lowercase.
    public var rules: [String: Workspace]
    /// What each shortcut does.
    public var shortcuts: [Shortcut: Binding]
    /// Whether the program asks once a day for a newer version.
    public var checksForUpdates: Bool

    /// The settings of the program until someone changes one.
    public static let standard = Settings(
        initialWorkspace: .first,
        // Which app goes where is up to the person.
        rules: [:],
        shortcuts: (0...9).reduce(
            into: [Shortcut(modifiers: [.option], key: "tab"): Binding.command(.previous)]
        ) { shortcuts, number in
            guard let workspace = Workspace(String(number)) else { return }
            let key = String(number)
            shortcuts[Shortcut(modifiers: [.option], key: key)] = .command(
                .workspace(workspace))
            shortcuts[Shortcut(modifiers: [.option, .shift], key: key)] = .command(
                .send(workspace, nil))
        }
        .merging(
            // The second display, with the key after 0.
            Workspace.ofOtherDisplays(1).flatMap { workspace in
                [
                    (
                        Shortcut(modifiers: [.option], key: "minus"),
                        .command(.workspace(workspace))
                    ),
                    (
                        Shortcut(modifiers: [.option, .shift], key: "minus"),
                        .command(.send(workspace, nil))
                    ),
                ]
            }
        ) { $1 }
    )

    /// Creates settings with other values.
    public init(
        initialWorkspace: Workspace, rules: [String: Workspace], shortcuts: [Shortcut: Binding],
        checksForUpdates: Bool = true
    ) {
        self.initialWorkspace = initialWorkspace
        self.rules = rules
        self.shortcuts = shortcuts
        self.checksForUpdates = checksForUpdates
    }

    /// Makes one change.
    public mutating func apply(_ change: Change) {
        switch change {
        case .rule(let appID, let workspace): rules[appID.name] = workspace
        case .shortcut(let shortcut, let command):
            shortcuts[shortcut] = command.map(Binding.command)
        }
    }
}

/// One change to the settings. Without a value, it removes the rule or the shortcut.
public enum Change: Equatable, Sendable {
    case rule(AppID, Workspace?)
    case shortcut(Shortcut, Command?)
}

/// The bundle ID of an app, such as `org.mozilla.firefox`.
public struct AppID: Hashable, Sendable {
    /// The ID in lowercase, because macOS ignores the case.
    public let name: String

    /// Accepts letters, digits, dots, hyphens, and underscores.
    public init?(_ name: String) {
        let isValid = name.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "-"),
                UInt8(ascii: "_"):
                true
            default:
                false
            }
        }
        guard isValid, (1...255).contains(name.utf8.count), !name.hasPrefix("-") else { return nil }
        self.name = name.lowercased()
    }

    /// For names written in a test.
    init(known name: StaticString) {
        self.name = name.description
    }
}

/// A key with its modifiers, such as `option+shift+1`.
public struct Shortcut: Hashable, Sendable {
    /// A key that changes what another key does.
    public enum Modifier: String, CaseIterable, Sendable {
        case control, option, shift, command
    }

    /// The modifiers to hold.
    public let modifiers: Set<Modifier>
    /// The name of the key, from `keys`.
    public let key: String

    /// Every key that a shortcut can use, by its place on a US keyboard.
    public static let keys: Set<String> = {
        let letters = "abcdefghijklmnopqrstuvwxyz0123456789".map { String($0) }
        let named = [
            "tab", "space", "return", "escape", "delete", "left", "right", "up", "down", "home",
            "end", "pageup", "pagedown", "minus", "equal", "leftbracket", "rightbracket",
            "semicolon", "quote", "comma", "period", "slash", "backslash", "grave",
        ]
        return Set(letters + named).union(functionKeys)
    }()

    private static let functionKeys = Set((1...20).map { "f\($0)" })

    /// Reads the name, with the modifiers in any order.
    ///
    /// A key that types text needs Control, Option, or Command. Without one, the shortcut would
    /// take that key away from every app.
    public init?(_ name: String) {
        var parts = name.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let key = parts.popLast(), Self.keys.contains(key) else { return nil }
        let modifiers = parts.compactMap(Modifier.init)
        guard modifiers.count == parts.count, Set(modifiers).count == parts.count,
            Self.functionKeys.contains(key) || modifiers.contains(where: { $0 != .shift })
        else { return nil }
        self.init(modifiers: Set(modifiers), key: key)
    }

    init(modifiers: Set<Modifier>, key: String) {
        self.modifiers = modifiers
        self.key = key
    }

    /// The name with the modifiers in one fixed order.
    public var name: String {
        (Modifier.allCases.filter(modifiers.contains).map(\.rawValue) + [key])
            .joined(separator: "+")
    }
}

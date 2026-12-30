/// A named set of windows. Numbers are names too.
public struct Workspace: Hashable, Comparable, Sendable {
    /// The name, as typed in a command.
    public let name: String

    /// Accepts 1 to 32 lowercase letters, digits, or hyphens.
    ///
    /// `previous` is refused because commands use it to mean the workspace before this one, and a
    /// hyphen at the start because options begin with it.
    public init?(_ name: String) {
        let isValid = name.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"),
                UInt8(ascii: "-"):
                true
            default:
                false
            }
        }
        guard isValid, (1...32).contains(name.utf8.count), name != "previous", !name.hasPrefix("-")
        else { return nil }
        self.name = name
    }

    /// Numbers come first, in their order, so 10 follows 9.
    public static func < (one: Workspace, other: Workspace) -> Bool {
        switch (Int(one.name), Int(other.name)) {
        case (let a?, let b?): (a, one.name) < (b, other.name)
        case (_?, nil): true
        case (nil, _?): false
        case (nil, nil): one.name < other.name
        }
    }

    /// The workspace that is active when nothing else says which one.
    public static let first = Workspace(known: "1")

    /// The workspaces of the displays beside the main one: 10 for the first of them, then 11.
    static func ofOtherDisplays(_ count: Int) -> [Workspace] {
        (0..<max(0, count)).compactMap { Workspace(String(10 + $0)) }
    }

    /// For names written in this module, which the tests check.
    init(known name: StaticString) {
        self.name = name.description
    }
}

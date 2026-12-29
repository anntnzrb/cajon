/// The settings. Edit them here and rebuild: there is no configuration file.
public struct Settings: Sendable {
    /// The workspace that is active when the manager starts for the first time.
    public var initialWorkspace: Workspace
    /// The workspace for the new windows of each app, by bundle ID.
    public var rules: [String: Workspace]

    /// The settings the program ships with.
    public static let standard = Settings(
        initialWorkspace: Workspace(known: "1"),
        rules: [
            "org.mozilla.firefox": Workspace(known: "1"),
            "com.brave.Browser": Workspace(known: "1"),
            "org.alacritty": Workspace(known: "2"),
            "com.mitchellh.ghostty": Workspace(known: "2"),
            "com.raphaelamorim.rio": Workspace(known: "2"),
            "so.stencil.tern": Workspace(known: "2"),
            "com.superlogical.rex": Workspace(known: "2"),
            "dev.herdr.app": Workspace(known: "2"),
            "net.whatsapp.WhatsApp": Workspace(known: "4"),
        ]
    )

    /// Creates settings with other values.
    public init(initialWorkspace: Workspace, rules: [String: Workspace]) {
        self.initialWorkspace = initialWorkspace
        self.rules = rules
    }
}

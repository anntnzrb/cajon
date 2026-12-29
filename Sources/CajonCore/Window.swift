/// The number macOS gives a window.
public struct WindowID: Hashable, Sendable {
    /// The number itself.
    public let rawValue: UInt32

    /// Wraps a window number from macOS.
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// A window the manager tracks.
public struct Window: Equatable, Sendable {
    /// The bundle ID of the app that owns the window.
    public let appID: String
    /// The one workspace the window belongs to.
    public internal(set) var workspace: Workspace
    /// The window is minimized, in native fullscreen, or in a hidden app, so it is left alone.
    public internal(set) var isSetAside = false
}

import Foundation

/// The reply to `state`, `workspace`, `send`, and `focus`.
struct StateReport: Encodable {
    struct WindowReport: Encodable {
        let id: UInt32
        let appId: String
        let app: String
        let title: String
        let pid: Int32
        let workspace: String
        let focused: Bool
        let parked: Bool
        /// Minimized, in native fullscreen, or in a hidden app.
        let setAside: Bool
        /// For a parked window, where it returns to.
        let frame: SavedState.SavedFrame?
    }

    let ok = true
    let active: String
    let previous: String?
    let focused: UInt32?
    let workspaces: [String]
    /// Most recently focused first.
    let windows: [WindowReport]
}

/// The reply to a request that was refused.
struct Refusal: Encodable {
    let ok = false
    let error: String
    let message: String

    init(_ error: String) {
        self.error = error
        message =
            switch error {
            case "bad_command": "The command is not valid. Run `cajon --help`."
            case "invalid_workspace":
                "A workspace name has 1 to 32 lowercase letters, digits, or hyphens."
            case "window_not_found": "No managed window has that number. Run `cajon state`."
            case "no_focused_window": "No managed window has the keyboard."
            case "no_previous_workspace": "No other workspace has been active yet."
            case "standby": "Cajón is not managing windows. Run `cajon doctor`."
            case "not_running": "Cajón is not running."
            default: "The request failed."
            }
    }
}

/// The reply to `doctor`.
struct Diagnosis: Encodable {
    struct Problem: Encodable {
        let code: String
        let message: String
        let fix: String
    }

    let ok: Bool
    let status: String
    let problems: [Problem]
    let windows: Int
    let lastCrash: Date?
}

extension Diagnosis.Problem {
    static let noPermission = Self(
        code: "no_permission", message: "macOS does not let Cajón control windows.",
        fix: "Allow Cajón in System Settings, Privacy & Security. The setting is called "
            + "Accessibility, or System & App Protection Override from macOS 27.3.")

    static let repeatedCrashes = Self(
        code: "repeated_crashes",
        message: "Cajón crashed three times in a minute, so it returned every window and stopped.",
        fix: "Look at `cajon events --last 20 --debug`, then quit Cajón and start it again.")

    static func otherManager(_ name: String) -> Self {
        Self(
            code: "other_manager", message: "\(name) also manages windows, so Cajón waits.",
            fix: "Quit \(name).")
    }

    static func secureInput(_ app: String) -> Self {
        Self(
            code: "secure_input",
            message: "\(app) has Secure Input on, so macOS blocks the Option shortcuts.",
            fix: "Leave the password field, or quit \(app). The commands still work.")
    }

    static func shortcutsRefused(_ names: [String]) -> Self {
        Self(
            code: "shortcuts_refused", message: "macOS refused: \(names.joined(separator: ", ")).",
            fix: "Remove the same shortcut from other apps, or change the table and rebuild.")
    }

    static func appsNotAllowed(_ names: [String]) -> Self {
        Self(
            code: "apps_not_allowed",
            message: "macOS does not let Cajón control: \(names.joined(separator: ", ")).",
            fix: "Allow these apps for Cajón in System Settings, Privacy & Security.")
    }

    static func appsNotAnswering(_ names: [String]) -> Self {
        Self(
            code: "apps_not_answering",
            message: "These apps do not answer: \(names.joined(separator: ", ")).",
            fix: "Cajón tries again by itself. Quit the app if it stays frozen.")
    }

    static func windowsMisplaced(_ ids: [UInt32]) -> Self {
        Self(
            code: "windows_misplaced",
            message: "Not where they must be: \(ids.map(String.init).joined(separator: ", ")).",
            fix: "Run the command again. If it stays, the app refuses to move the window.")
    }

    static let notRunning = Self(
        code: "not_running", message: "Cajón is not running.", fix: "Run `cajon run`.")
}

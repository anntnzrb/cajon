package import CajonCore
package import Foundation

/// The reply to `state`, `workspace`, `send`, and `focus`.
package struct StateReport: Encodable {
    package struct WindowReport: Encodable {
        package let id: UInt32
        package let appId: String
        package let app: String
        package let title: String
        package let pid: Int32
        package let workspace: String
        package let focused: Bool
        package let parked: Bool
        /// Minimized, in native fullscreen, or in a hidden app.
        package let setAside: Bool
        /// For a parked window, where it returns to.
        package let frame: WindowFrame?

        package init(
            id: UInt32, appId: String, app: String, title: String, pid: Int32, workspace: String,
            focused: Bool, parked: Bool, setAside: Bool, frame: WindowFrame?
        ) {
            self.id = id
            self.appId = appId
            self.app = app
            self.title = title
            self.pid = pid
            self.workspace = workspace
            self.focused = focused
            self.parked = parked
            self.setAside = setAside
            self.frame = frame
        }
    }

    package struct DisplayReport: Encodable {
        /// The same each time the display is connected.
        package let id: String
        package let frame: WindowFrame

        package init(id: String, frame: WindowFrame) {
            self.id = id
            self.frame = frame
        }
    }

    package let ok = true
    /// The version of the running manager, which can be older than the command.
    package let version = CajonProtocol.version
    package let active: String
    package let previous: String?
    package let focused: UInt32?
    package let workspaces: [String]
    /// The main one first. Mirrored displays count as one.
    package let displays: [DisplayReport]
    /// Most recently focused first.
    package let windows: [WindowReport]

    package init(
        active: String, previous: String?, focused: UInt32?, workspaces: [String],
        displays: [DisplayReport], windows: [WindowReport]
    ) {
        self.active = active
        self.previous = previous
        self.focused = focused
        self.workspaces = workspaces
        self.displays = displays
        self.windows = windows
    }
}

/// The reply to `settings`, `rule`, and `bind`.
package struct SettingsReport: Encodable {
    package let ok = true
    package let version = CajonProtocol.version
    package let rules: [String: String]
    package let shortcuts: [String: String]
    /// Whether a change stays after a restart.
    package let persistent: Bool

    package init(_ settings: Settings, persistent: Bool) {
        let text = SettingsText(settings)
        self.persistent = persistent
        rules = text.rules
        shortcuts = text.shortcuts
    }
}

/// The reply to a request that was refused.
package struct Refusal: Encodable {
    package let ok = false
    package let error: String
    package let message: String

    package init(_ error: String) {
        self.error = error
        message =
            switch error {
            case "bad_command": "The command is not valid. Run `cajon --help`."
            case "bad_request": "The request is not valid. Run `cajon api openapi`."
            case "unknown_operation": "There is no such operation. Run `cajon api openapi`."
            case "invalid_workspace":
                "A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not "
                    + "start with a hyphen."
            case "invalid_app":
                "The app is not a bundle ID such as org.mozilla.firefox. `cajon state` shows "
                    + "it as app_id."
            case "invalid_shortcut":
                "A shortcut is a key after control, option, or command, such as option+shift+b. "
                    + "Run `cajon guide`."
            case "shortcut_refused":
                "macOS refused the shortcut, so nothing changed. Choose another one."
            case "not_saved": "The settings could not be saved, so nothing changed."
            case "window_not_found": "No managed window has that number. Run `cajon state`."
            case "no_focused_window": "No managed window has the keyboard."
            case "no_previous_workspace": "No other workspace has been active yet."
            case "standby": "cajon is not managing windows. Run `cajon doctor`."
            case "not_running": "cajon is not running. Open cajon.app, or run `open -a cajon`."
            default: "The request failed."
            }
    }

    /// The HTTP status.
    package var status: Int {
        switch error {
        case "bad_command", "bad_request", "invalid_workspace", "invalid_app", "invalid_shortcut":
            400
        case "unknown_operation", "window_not_found": 404
        case "no_focused_window", "no_previous_workspace", "shortcut_refused": 409
        case "standby": 503
        default: 500
        }
    }
}

/// The reply to `doctor`.
package struct Diagnosis: Encodable {
    package struct Problem: Encodable {
        package let code: String
        package let message: String
        package let fix: String

        package init(code: String, message: String, fix: String) {
            self.code = code
            self.message = message
            self.fix = fix
        }
    }

    package let ok: Bool
    package let version = CajonProtocol.version
    package let status: String
    package let problems: [Problem]
    package let windows: Int
    package let lastCrash: Date?

    package init(ok: Bool, status: String, problems: [Problem], windows: Int, lastCrash: Date?) {
        self.ok = ok
        self.status = status
        self.problems = problems
        self.windows = windows
        self.lastCrash = lastCrash
    }
}

extension Diagnosis.Problem {
    package static let noPermission = Self(
        code: "no_permission", message: "macOS does not let cajon control windows.",
        fix: "Allow cajon in System Settings, Privacy & Security. The setting is called "
            + "Accessibility, or System & App Protection Override from macOS 27.3.")

    package static let repeatedCrashes = Self(
        code: "repeated_crashes",
        message: "cajon crashed three times in a minute, so it returned every window and stopped.",
        fix: "Look at `cajon events --last 20 --debug`, then quit cajon and start it again.")

    package static func otherManager(_ name: String) -> Self {
        Self(
            code: "other_manager", message: "\(name) also manages windows, so cajon waits.",
            fix: "Quit \(name).")
    }

    package static func secureInput(_ app: String) -> Self {
        Self(
            code: "secure_input",
            message: "\(app) has Secure Input on, so macOS blocks the Option shortcuts.",
            fix: "Leave the password field, or quit \(app). The commands still work.")
    }

    package static func notSaved(_ directory: String) -> Self {
        Self(
            code: "not_saved",
            message: "cajon cannot write its files, so it leaves windows on screen.",
            fix: "Free some disk space, and check that you can write to \(directory).")
    }

    package static let stageManager = Self(
        code: "stage_manager",
        message: "Stage Manager is on, and it moves the same windows as cajon.",
        fix: "Turn it off in System Settings, Desktop & Dock.")

    package static func shortcutsRefused(_ names: [String]) -> Self {
        Self(
            code: "shortcuts_refused", message: "macOS refused: \(names.joined(separator: ", ")).",
            fix: "Remove the same shortcut from other apps, or bind another one with `cajon bind`.")
    }

    package static func appsNotAllowed(_ names: [String]) -> Self {
        Self(
            code: "apps_not_allowed",
            message: "macOS does not let cajon control: \(names.joined(separator: ", ")).",
            fix: "Allow these apps for cajon in System Settings, Privacy & Security.")
    }

    package static func appsNotAnswering(_ names: [String]) -> Self {
        Self(
            code: "apps_not_answering",
            message: "These apps do not answer: \(names.joined(separator: ", ")).",
            fix: "cajon tries again by itself. Quit the app if it stays frozen.")
    }

    package static func windowsMisplaced(_ ids: [UInt32]) -> Self {
        Self(
            code: "windows_misplaced",
            message: "Not where they must be: \(ids.map(String.init).joined(separator: ", ")).",
            fix: "Run the command again. If it stays, the app refuses to move the window.")
    }

    package static let notRunning = Self(
        code: "not_running", message: "cajon is not running.",
        fix: "Open cajon.app, or run `open -a cajon`.")
}

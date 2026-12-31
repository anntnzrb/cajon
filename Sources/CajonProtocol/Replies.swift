package import CajonCore
package import Foundation

/// The reply to `state`, `workspace`, `send`, and `focus`.
package struct StateReport: Codable {
    package struct WindowReport: Codable {
        package let id: UInt32
        package let appId: String
        package let app: String
        package let title: String
        package let pid: Int32
        package let workspace: String
        /// The `id` of the display that shows the workspace, or that would show it.
        package let display: String?
        package let focused: Bool
        package let parked: Bool
        /// Minimized, in native fullscreen, or in a hidden app.
        package let setAside: Bool
        /// For a parked window, where it returns to.
        package let frame: WindowFrame?

        package init(
            id: UInt32, appId: String, app: String, title: String, pid: Int32, workspace: String,
            display: String?, focused: Bool, parked: Bool, setAside: Bool, frame: WindowFrame?
        ) {
            self.id = id
            self.appId = appId
            self.app = app
            self.title = title
            self.pid = pid
            self.workspace = workspace
            self.display = display
            self.focused = focused
            self.parked = parked
            self.setAside = setAside
            self.frame = frame
        }
    }

    package struct DisplayReport: Codable {
        /// The same each time the display is connected.
        package let id: String
        /// The name that macOS shows.
        package let name: String
        package let main: Bool
        /// The workspace that it shows.
        package let workspace: String
        package let frame: WindowFrame
        /// The part without the menu bar and the Dock.
        package let usable: WindowFrame

        package init(
            id: String, name: String, main: Bool, workspace: String, frame: WindowFrame,
            usable: WindowFrame
        ) {
            self.id = id
            self.name = name
            self.main = main
            self.workspace = workspace
            self.frame = frame
            self.usable = usable
        }
    }

    package struct WorkspaceReport: Codable {
        package let name: String
        /// The `id` of the display that shows it, or that would show it.
        package let display: String?
        /// Whether a display shows it now.
        package let visible: Bool
        /// Whether it has the keyboard.
        package let active: Bool
        /// The numbers of its windows, most recently focused first.
        package let windows: [UInt32]

        package init(
            name: String, display: String?, visible: Bool, active: Bool, windows: [UInt32]
        ) {
            self.name = name
            self.display = display
            self.visible = visible
            self.active = active
            self.windows = windows
        }
    }

    package let ok: Bool
    /// The version of the running manager, which can be older than the command.
    package let version: String
    /// The workspace with the keyboard.
    package let active: String
    package let previous: String?
    package let focused: UInt32?
    /// Those with windows, and those on a display.
    package let workspaces: [WorkspaceReport]
    /// The main one first. Mirrored displays count as one.
    package let displays: [DisplayReport]
    /// Most recently focused first.
    package let windows: [WindowReport]

    package init(
        active: String, previous: String?, focused: UInt32?, workspaces: [WorkspaceReport],
        displays: [DisplayReport], windows: [WindowReport]
    ) {
        ok = true
        version = CajonProtocol.version
        self.active = active
        self.previous = previous
        self.focused = focused
        self.workspaces = workspaces
        self.displays = displays
        self.windows = windows
    }
}

/// The reply to `settings`, `rule`, `bind`, and `reload`.
package struct SettingsReport: Codable {
    /// Why a change is lost when cajon restarts or reads the settings again.
    package enum Unsaved: String, Codable, CaseIterable, Sendable {
        /// A Nix module or `--settings` has the settings.
        case declared
        /// The file has comments, which cajon would erase.
        case comments
        /// The file has changes that cajon has not read.
        case edited
        /// The file cannot be written, for example because it is a link to the Nix store.
        case readOnly = "read_only"
        /// The program `init` made the change, and makes it again each time.
        case `init`
    }

    package let ok: Bool
    package let version: String
    package let rules: [String: String]
    package let shortcuts: [String: String]
    /// Whether a change stays after a restart.
    package let persistent: Bool
    /// Why it does not stay.
    package let unsaved: Unsaved?
    /// Whether cajon asks once a day for a newer version.
    package let checkUpdates: Bool
    /// The path of the settings file, also when it does not exist yet.
    package let file: String

    package init(_ settings: Settings, unsaved: Unsaved?, file: String) {
        ok = true
        version = CajonProtocol.version
        persistent = unsaved == nil
        self.unsaved = unsaved
        self.file = file
        checkUpdates = settings.checksForUpdates
        rules = settings.rules.mapValues(\.name)
        shortcuts = settings.shortcuts.reduce(into: [:]) {
            $0[$1.key.name] = Request.line(of: $1.value)
        }
    }
}

/// The reply to `diagnostics`.
package struct DiagnosticsReport: Codable {
    package let ok: Bool
    package let version: String
    /// Markdown, to paste into a report.
    package let text: String

    package init(text: String) {
        ok = true
        version = CajonProtocol.version
        self.text = text
    }
}

/// The reply to a request that was refused.
package struct Refusal: Encodable {
    /// Why it was refused. `docs/cli.md` lists each one.
    package enum Reason: String, CaseIterable, Sendable {
        case badCommand = "bad_command"
        case badRequest = "bad_request"
        case unknownOperation = "unknown_operation"
        case invalidWorkspace = "invalid_workspace"
        case invalidApp = "invalid_app"
        case invalidShortcut = "invalid_shortcut"
        case programNotAllowed = "program_not_allowed"
        case shortcutRefused = "shortcut_refused"
        case invalidSettings = "invalid_settings"
        case notSaved = "not_saved"
        case windowNotFound = "window_not_found"
        case noFocusedWindow = "no_focused_window"
        case noPreviousWorkspace = "no_previous_workspace"
        case standby
        case notRunning = "not_running"
        case noReply = "no_reply"

        package var message: String {
            switch self {
            case .badCommand: "The command is not valid. Run `cajon --help`."
            case .badRequest: "The request is not valid. Run `cajon api openapi`."
            case .unknownOperation: "There is no such operation. Run `cajon api openapi`."
            case .invalidWorkspace:
                "A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not "
                    + "start with a hyphen. The name `previous` is taken."
            case .invalidApp:
                "The app is not a bundle ID such as org.mozilla.firefox. `cajon state` shows "
                    + "it as app_id."
            case .invalidShortcut:
                "A shortcut is a key after control, option, or command, such as option+shift+b. "
                    + "Run `cajon guide`."
            case .programNotAllowed:
                "Only the settings file can make a shortcut start a program. `cajon settings` "
                    + "shows where it is."
            case .shortcutRefused:
                "macOS refused the shortcut, so nothing changed. Choose another one."
            case .invalidSettings:
                "The settings file is not valid, so nothing changed. Run `cajon check-settings`."
            case .notSaved: "The settings could not be saved, so nothing changed."
            case .windowNotFound: "No managed window has that number. Run `cajon state`."
            case .noFocusedWindow: "No managed window has the keyboard."
            case .noPreviousWorkspace: "No other workspace has been active yet."
            case .standby: "cajon is not managing windows. Run `cajon doctor`."
            case .notRunning: "cajon is not running. Open cajon.app, or run `open -a cajon`."
            case .noReply: "cajon stopped before it answered. Run `cajon doctor`."
            }
        }

        /// The HTTP status. `nil` when the client says it, because no manager answered.
        package var status: Int? {
            switch self {
            case .badCommand, .badRequest, .invalidWorkspace, .invalidApp, .invalidShortcut,
                .programNotAllowed, .invalidSettings:
                400
            case .unknownOperation, .windowNotFound: 404
            case .noFocusedWindow, .noPreviousWorkspace, .shortcutRefused: 409
            case .notSaved: 500
            case .standby: 503
            case .notRunning, .noReply: nil
            }
        }
    }

    package let ok = false
    package let error: String
    package let message: String
    /// Only from `cajon diagnostics` without a manager: what the files say, as Markdown.
    package let text: String?
    private let reason: Reason?

    /// The client gives a message that names the mistake. The others have the one of the reason.
    package init(_ error: String, message: String? = nil, text: String? = nil) {
        self.error = error
        self.text = text
        reason = Reason(rawValue: error)
        self.message = message ?? reason?.message ?? "The request failed."
    }

    /// The HTTP status.
    package var status: Int { reason?.status ?? 500 }

    private enum CodingKeys: CodingKey {
        case ok, error, message, text
    }
}

/// The reply to `doctor`.
package struct Diagnosis: Codable {
    package struct Problem: Codable {
        /// What can be wrong. `docs/cli.md` lists each one.
        package enum Code: String, CaseIterable, Sendable {
            case notRunning = "not_running"
            case noPermission = "no_permission"
            case otherManager = "other_manager"
            case repeatedCrashes = "repeated_crashes"
            case secureInput = "secure_input"
            case shortcutsRefused = "shortcuts_refused"
            case stageManager = "stage_manager"
            case notSaved = "not_saved"
            case invalidSettings = "invalid_settings"
            case programFailed = "program_failed"
            case appsNotAllowed = "apps_not_allowed"
            case appsNotAnswering = "apps_not_answering"
            case windowsMisplaced = "windows_misplaced"

            package var meaning: String {
                switch self {
                case .notRunning: "The manager is not running, or a sandbox blocks the connection"
                case .noPermission: "macOS does not let cajon control windows"
                case .otherManager: "Another window manager runs, so cajon waits"
                case .repeatedCrashes:
                    "It crashed three times in a minute, so it returned every window and stopped"
                case .secureInput:
                    "An app blocks the shortcuts that use only Option and Shift, usually for a "
                        + "password field"
                case .shortcutsRefused:
                    "macOS refused some shortcuts, usually because another app has them"
                case .stageManager: "Stage Manager is on"
                case .notSaved: "cajon cannot write its files, so it leaves windows on screen"
                case .invalidSettings:
                    "The settings file has a mistake, so cajon does not use it"
                case .programFailed: "`init` or the program of a shortcut failed"
                case .appsNotAllowed: "macOS does not let cajon control some apps"
                case .appsNotAnswering:
                    "Some apps are frozen or very slow. cajon retries automatically"
                case .windowsMisplaced: "Some windows did not move where they had to"
                }
            }
        }

        package let code: String
        package let message: String
        package let fix: String
        /// The same for someone who reads it in the menu, when `fix` names a command.
        package private(set) var menuFix: String?

        package init(code: Code, message: String, fix: String, menuFix: String? = nil) {
            self.code = code.rawValue
            self.message = message
            self.fix = fix
            self.menuFix = menuFix
        }

        private enum CodingKeys: CodingKey {
            case code, message, fix
        }
    }

    package let ok: Bool
    package let version: String
    /// The commit that the running manager was built from.
    package let commit: String?
    package let status: String
    package let problems: [Problem]
    package let windows: Int
    package let displays: Int
    package let lastCrash: Date?
    /// The path of the settings file. `nil` when no manager says which one it uses.
    package let settingsFile: String?

    package init(
        ok: Bool, status: String, problems: [Problem], windows: Int, displays: Int,
        lastCrash: Date?, settingsFile: String?
    ) {
        self.ok = ok
        version = CajonProtocol.version
        commit = Installation.commit
        self.settingsFile = settingsFile
        self.status = status
        self.problems = problems
        self.windows = windows
        self.displays = displays
        self.lastCrash = lastCrash
    }
}

extension Diagnosis.Problem {
    package static var noPermission: Self {
        if #available(macOS 27.3, *) {
            noPermission(hasSwitch: false)
        } else {
            noPermission(hasSwitch: true)
        }
    }

    /// macOS 27.3 renamed the setting, and replaced the switch of each app with a list.
    package static func noPermission(hasSwitch: Bool) -> Self {
        Self(
            code: .noPermission, message: "macOS does not let cajon control windows.",
            fix: hasSwitch
                ? "Turn on cajon in System Settings, Privacy & Security, Device Control and Data "
                    + "Access."
                : "In \(override), click +, choose cajon, and then Override System Protections.")
    }

    private static let override =
        "System Settings, Privacy & Security, System & App Protection Override"

    package static let repeatedCrashes = Self(
        code: .repeatedCrashes,
        message: "cajon crashed three times in a minute, so it returned every window and stopped.",
        fix: "Look at `cajon events --last 20 --debug`, then quit cajon and start it again.",
        menuFix: "Choose Copy Diagnostics to report it. Then quit cajon and open it again.")

    package static func otherManager(_ name: String) -> Self {
        Self(
            code: .otherManager, message: "\(name) also manages windows, so cajon waits.",
            fix: "Quit \(name).")
    }

    package static func secureInput(_ app: String) -> Self {
        Self(
            code: .secureInput,
            message: "\(app) has Secure Input on, so macOS blocks the Option shortcuts.",
            fix: "Leave the password field, or quit \(app). The commands still work.",
            menuFix: "Leave the password field, or quit \(app). This menu still works.")
    }

    package static func notSaved(_ directory: String) -> Self {
        Self(
            code: .notSaved,
            message: "cajon cannot write its files, so it leaves windows on screen.",
            fix: "Free some disk space, and check that you can write to \(directory).")
    }

    package static func invalidSettings(_ mistake: String) -> Self {
        Self(
            code: .invalidSettings,
            message: "The settings file has a mistake, so cajon does not use it. \(mistake)",
            fix: "Correct the file, then run `cajon reload`.",
            menuFix: "Correct the file, then choose Reload Settings.")
    }

    /// - Parameter failures: Such as "`init` ended with status 1."
    package static func programFailed(_ failures: [String]) -> Self {
        let log = "~/Library/Logs/cajon.log has what it wrote."
        return Self(
            code: .programFailed, message: failures.joined(separator: " "),
            fix: "\(log) Correct it, then run `cajon reload`.",
            menuFix: "\(log) Correct it, then choose Reload Settings.")
    }

    package static let stageManager = Self(
        code: .stageManager,
        message: "Stage Manager is on, and it moves the same windows as cajon.",
        fix: "Turn it off in System Settings, Desktop & Dock.")

    package static func shortcutsRefused(_ names: [String]) -> Self {
        Self(
            code: .shortcutsRefused, message: "macOS refused: \(names.joined(separator: ", ")).",
            fix: "Remove the same shortcut from other apps, or bind another one with `cajon bind`.",
            menuFix:
                "Remove the same shortcut from other apps, or choose another one in the settings.")
    }

    package static func appsNotAllowed(_ names: [String]) -> Self {
        Self(
            code: .appsNotAllowed,
            message: "macOS does not let cajon control: \(names.joined(separator: ", ")).",
            fix: "In \(override), remove cajon. Then add it again, and choose Override System "
                + "Protections.")
    }

    package static func appsNotAnswering(_ names: [String]) -> Self {
        Self(
            code: .appsNotAnswering,
            message: "These apps do not answer, or too slowly: \(names.joined(separator: ", ")).",
            fix: "cajon retries automatically. Quit the app if it stays frozen.")
    }

    package static func windowsMisplaced(_ ids: [UInt32]) -> Self {
        Self(
            code: .windowsMisplaced,
            message: "Not where they must be: \(ids.map(String.init).joined(separator: ", ")).",
            fix: "Run the command again. If it stays, the app refuses to move the window.",
            menuFix: "Open the workspace again. If it stays, the app refuses to move the window.")
    }

    package static let notRunning = Self(
        code: .notRunning, message: "cajon is not running.",
        fix: "Open cajon.app, or run `open -a cajon`.")

    /// The same from the client, which can also say where to look when that does not help.
    package static let notAnswering = Self(
        code: .notRunning, message: notRunning.message,
        fix: "\(notRunning.fix) If it still does not answer, run `cajon diagnostics`.")

    /// macOS refused the connection of the client, so nobody knows whether a manager runs.
    package static let blocked = Self(
        code: .notRunning,
        message: "macOS does not let this program connect to cajon, which can still be running.",
        fix: "Run the command outside of your sandbox. `cajon diagnostics` says more.")
}

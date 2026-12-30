import CajonProtocol
import Foundation
import ServiceManagement

/// Starts the manager at login, and again after a crash.
///
/// The agent is a file inside the app, so nothing stays behind when the app is deleted.
package enum LoginItem {
    private static let agent = SMAppService.agent(plistName: "io.github.anntnzrb.cajon.plist")
    /// The agents of the nix-darwin and the Home Manager module.
    private static let modules = ["org.nixos.cajon", "org.nix-community.home.cajon"]

    /// Where the messages go, because `launchd` drops them.
    static let log = URL.libraryDirectory.appending(path: "Logs/cajon.log")

    /// Whether a Nix module started this program.
    static var isFromModule: Bool {
        modules.contains(ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] ?? "")
    }

    /// Lets `launchd` start the manager, now and at every login.
    ///
    /// Returns `false` when it did not, for example because the user turned the login item off.
    package static func start() -> Bool {
        let agents = URL.libraryDirectory.appending(path: "LaunchAgents")
        let hasModule = modules.contains {
            FileManager.default.fileExists(atPath: agents.appending(path: "\($0).plist").path)
        }
        guard !hasModule, agent.status != .requiresApproval else { return false }
        do {
            // macOS can refuse to start an app that changed after it was registered.
            if agent.status == .enabled { try agent.unregister() }
            try agent.register()
            return true
        } catch {
            Log.error("cannot start at login: \(error)")
            return false
        }
    }

    /// Removes the login item when a Nix module starts the manager, so that only one of them does.
    package static func leaveToModule() {
        guard isFromModule, agent.status == .enabled else { return }
        do {
            try agent.unregister()
        } catch {
            Log.error("cannot remove the login item: \(error)")
        }
        // The other copy returns its windows before it ends.
        for _ in 0..<50 where Runner.isRunning { usleep(100_000) }
    }

    /// Makes macOS forget the app: its login item and its permissions.
    ///
    /// Only the app can remove its login item, so an uninstaller calls this first.
    package static func unregister() -> Bool {
        do {
            if agent.status == .enabled || agent.status == .requiresApproval {
                try agent.unregister()
            }
            let reset = try Process.run(
                URL(filePath: "/usr/bin/tccutil"),
                arguments: ["reset", "All", "io.github.anntnzrb.cajon"])
            reset.waitUntilExit()
            return reset.terminationStatus == 0
        } catch {
            Log.error("cannot remove the login item and the permission: \(error)")
            return false
        }
    }

    /// Writes messages to a file.
    package static func keepLog() {
        // Without a log, the manager still works.
        _ = unsafe freopen(log.path(percentEncoded: false), "a", stderr)
    }
}

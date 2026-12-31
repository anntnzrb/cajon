import CajonCore
import CajonProtocol
import Foundation

/// What the files and macOS say when the client cannot connect, for `cajon diagnostics`.
///
/// It runs in the client, and it only reads. `Storage.load` and `Journal.init` move a damaged file,
/// so it uses neither of them. A manager can still run, for example when a sandbox blocks the
/// client, so it says only what the files show.
package enum StoppedManager {
    /// - Parameter reason: Why the connection failed, such as "connect: Permission denied".
    package static func report(_ reason: String) -> String {
        report(reason, storage: .standard, log: LoginItem.log)
    }

    static func report(_ reason: String, storage: Storage, log: URL) -> String {
        let state = SavedState.file(in: storage.directory)
        let (saved, summary) = read(state)
        let starts = saved?.unfinishedStarts.map { $0.ISO8601Format() }
        let files = [
            storage.directory, URL(filePath: storage.socket),
            URL(filePath: storage.socket + ".lock"), state, storage.journal, log,
            storage.settingsFile, storage.initFile,
        ]
        return Diagnostics.document(
            facts: [
                ("Connection to the manager", reason),
                (
                    "Starts without a normal quit yet",
                    starts.map { $0.isEmpty ? "none" : $0.joined(separator: ", ") } ?? "unknown"
                ),
                ("Saved state", summary),
            ],
            sections: [
                Diagnostics.section(
                    "Files", "What is where cajon keeps its files",
                    files.map(Diagnostics.describe)),
                Diagnostics.section(
                    "Windows", "What state.json says. A start finds them again from this",
                    saved.map(windows) ?? ["unknown"]),
            ], log: log, journal: Journal.last(20, in: storage.journal))
    }

    private static func read(_ file: URL) -> (state: SavedState?, summary: String) {
        // Reading something else, such as a pipe, could wait forever.
        guard Diagnostics.isRegular(file) else { return (nil, "none that can be read") }
        do {
            let state = try JSON.decoder.decode(SavedState.self, from: Data(contentsOf: file))
            guard !Storage.bootSession.isEmpty else {
                return (state, "macOS does not say whether it is from before a restart")
            }
            let isCurrent = state.bootSession == Storage.bootSession
            return (
                state,
                isCurrent
                    ? "from this run of macOS"
                    : "from before the Mac restarted, so its window numbers mean nothing now"
            )
        } catch {
            return (
                nil,
                "state.json cannot be read. The next start tries to keep a copy, so copy it first"
            )
        }
    }

    private static func windows(of state: SavedState) -> [String] {
        let layouts = state.savedPlaces.layouts
        return state.windows.map { window in
            // The newest set of displays can lack it, for example after one was disconnected.
            let id = WindowID(rawValue: window.id)
            let frame = layouts.lazy.compactMap { $0.frames[id] }.first
            return "\(window.id): workspace \(window.workspace), "
                + (window.parked ? "parked" : "not parked")
                + ", last known at \(Diagnostics.describe(frame))"
        }
    }
}

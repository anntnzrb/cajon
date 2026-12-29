import CajonCore
import Foundation

/// What survives a restart or a crash.
struct SavedState: Codable, Equatable {
    struct SavedWindow: Codable, Equatable {
        let id: UInt32
        let pid: Int32
        let workspace: String
        /// Where a parked window returns to.
        let frame: SavedFrame?
    }

    struct SavedFrame: Codable, Equatable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double

        init(_ frame: Frame) {
            (x, y, width, height) = (frame.x, frame.y, frame.width, frame.height)
        }

        var frame: Frame { Frame(x: x, y: y, width: width, height: height) }
    }

    /// When the Mac started. Window numbers mean nothing after a reboot.
    var bootTime: Int
    var active: String
    var previous: String?
    /// Most recently focused first.
    var windows: [SavedWindow]
    /// Recent starts that did not end with a normal quit.
    var unfinishedStarts: [Date]
}

/// The files of the manager, readable only by the user.
struct Storage {
    let directory: URL

    static var standard: Storage {
        Storage(directory: .applicationSupportDirectory.appending(path: "Cajon"))
    }

    var socket: String { directory.appending(path: "control.sock").path(percentEncoded: false) }
    var journal: URL { directory.appending(path: "journal.jsonl") }
    private var state: URL { directory.appending(path: "state.json") }

    func prepare() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    func save(_ value: SavedState) throws {
        try JSON.line(value).write(to: state, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: state.path)
    }

    /// `nil` when there is nothing to restore. A damaged file is kept beside the new one.
    func load() -> SavedState? {
        guard let data = try? Data(contentsOf: state) else { return nil }
        do {
            return try JSON.decoder.decode(SavedState.self, from: data)
        } catch {
            let copy = directory.appending(path: "state.damaged.json")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.moveItem(at: state, to: copy)
            Log.error("the saved state is damaged, and a copy is in \(copy.path): \(error)")
            return nil
        }
    }

    /// The start time of the Mac, in seconds.
    static var bootTime: Int {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        // The size matches the buffer.
        guard unsafe sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return 0 }
        return time.tv_sec
    }
}

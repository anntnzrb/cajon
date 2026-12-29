import CajonCore
import CajonProtocol
import Foundation

/// What survives a restart or a crash.
struct SavedState: Codable, Equatable {
    struct SavedWindow: Codable, Equatable {
        let id: UInt32
        let pid: Int32
        let workspace: String
        let parked: Bool
    }

    /// Where the windows were with one set of displays.
    struct SavedLayout: Codable, Equatable {
        struct SavedDisplay: Codable, Equatable {
            let id: String
            let frame: WindowFrame
        }

        struct SavedPlace: Codable, Equatable {
            let window: UInt32
            let frame: WindowFrame
        }

        let displays: [SavedDisplay]
        let places: [SavedPlace]
    }

    /// When the Mac started. Window numbers mean nothing after a reboot.
    var bootTime: Int
    var active: String
    var previous: String?
    /// Most recently focused first.
    var windows: [SavedWindow]
    /// The most recent displays first.
    var places: [SavedLayout]
    /// Recent starts that did not end with a normal quit.
    var unfinishedStarts: [Date]

    static func layouts(of places: Places) -> [SavedLayout] {
        places.layouts.map { layout, frames in
            SavedLayout(
                displays: layout.displays.map { .init(id: $0.id, frame: WindowFrame($0.frame)) },
                places: frames.sorted { $0.key.rawValue < $1.key.rawValue }.map {
                    .init(window: $0.key.rawValue, frame: WindowFrame($0.value))
                })
        }
    }

    var savedPlaces: Places {
        places.reversed().reduce(into: Places()) { result, saved in
            let layout = Layout(saved.displays.map { Display(id: $0.id, frame: $0.frame.frame) })
            let frames = saved.places.map { (WindowID(rawValue: $0.window), $0.frame.frame) }
            result.remember(Dictionary(frames) { $1 }, in: layout)
        }
    }
}

/// The files of the manager, readable only by the user.
struct Storage {
    let directory: URL

    static var standard: Storage {
        Storage(directory: LocalSocket.standardDirectory)
    }

    var socket: String { LocalSocket.path(in: directory) }
    var journal: URL { directory.appending(path: "journal.jsonl") }

    func prepare() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    func save(_ value: SavedState) throws { try write(value, to: "state") }

    func save(_ value: SettingsText) throws { try write(value, to: "settings") }

    /// `nil` when there is nothing to restore.
    func load() -> SavedState? { read("state") }

    /// `nil` when no client has changed the settings.
    func loadSettings() -> SettingsText? { read("settings") }

    private func write(_ value: some Encodable, to name: String) throws {
        let file = directory.appending(path: "\(name).json")
        try JSON.line(value).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Reads a file. A damaged one is kept beside the new one.
    private func read<T: Decodable>(_ name: String) -> T? {
        let file = directory.appending(path: "\(name).json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        do {
            return try JSON.decoder.decode(T.self, from: data)
        } catch {
            let copy = directory.appending(path: "\(name).damaged.json")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.moveItem(at: file, to: copy)
            Log.error("\(name).json is damaged, and a copy is in \(copy.path): \(error)")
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

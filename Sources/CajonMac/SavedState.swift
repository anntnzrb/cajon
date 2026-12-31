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
        /// Its size can belong to another set of displays. Missing in the files of version 0.1.0.
        var unplaced: Bool?
    }

    /// Where the windows were with one set of displays.
    struct SavedLayout: Codable, Equatable {
        struct SavedDisplay: Codable, Equatable {
            let id: String
            let frame: WindowFrame
            /// Missing in the files of version 0.1.0.
            let usable: WindowFrame?
        }

        struct SavedPlace: Codable, Equatable {
            let window: UInt32
            let frame: WindowFrame
        }

        let displays: [SavedDisplay]
        let places: [SavedPlace]
    }

    /// The run of macOS that gave the window numbers. They mean nothing after a reboot.
    var bootSession: String
    var active: String
    var previous: String?
    /// The workspace of the main display. Missing in the files of version 0.1.0.
    var main: String?
    /// Most recently focused first.
    var windows: [SavedWindow]
    /// The most recent displays first.
    var places: [SavedLayout]
    /// Recent starts that did not end with a normal quit.
    var unfinishedStarts: [Date]

    static func file(in directory: URL) -> URL { directory.appending(path: "state.json") }

    static func layouts(of places: Places) -> [SavedLayout] {
        places.layouts.map { layout, frames in
            SavedLayout(
                displays: layout.displays.map {
                    .init(
                        id: $0.id, frame: WindowFrame($0.frame), usable: WindowFrame($0.usable))
                },
                places: frames.sorted { $0.key.rawValue < $1.key.rawValue }.map {
                    .init(window: $0.key.rawValue, frame: WindowFrame($0.value))
                })
        }
    }

    var savedPlaces: Places {
        places.reversed().reduce(into: Places()) { result, saved in
            let layout = Layout(
                saved.displays.map {
                    Display(id: $0.id, frame: $0.frame.frame, usable: $0.usable?.frame)
                })
            let frames = saved.places.map { (WindowID(rawValue: $0.window), $0.frame.frame) }
            result.remember(Dictionary(frames) { $1 }, in: layout)
        }
    }
}

/// The files of the manager, readable only by the user.
struct Storage {
    let directory: URL
    /// The folder with the settings file and `init`, which belong to the person.
    let configuration: URL

    static var standard: Storage {
        let variable = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? ""
        // The specification says to ignore a relative path.
        let parent =
            variable.hasPrefix("/")
            ? URL(filePath: variable) : .homeDirectory.appending(path: ".config")
        return Storage(
            directory: LocalSocket.standardDirectory,
            configuration: parent.appending(path: "cajon"))
    }

    var socket: String { LocalSocket.path(in: directory) }
    var journal: URL { directory.appending(path: "journal.jsonl") }

    func prepare() throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    func save(_ value: SavedState) throws {
        try Self.write(JSON.line(value), to: SavedState.file(in: directory))
    }

    /// `nil` when there is nothing to restore. A damaged file is kept beside the new one.
    func load() -> SavedState? {
        let file = SavedState.file(in: directory)
        do {
            return try JSON.decoder.decode(SavedState.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            let copy = directory.appending(path: "state.damaged.json")
            Log.error("cannot read state.json, so it moves to \(copy.path): \(error)")
            do {
                try Self.replace(copy, with: file)
            } catch {
                Log.error("cannot move state.json: \(error)")
            }
            return nil
        }
    }

    // MARK: - The files of the person

    var settingsFile: URL { configuration.appending(path: "settings.json") }

    /// The program that starts with the manager, if there is one.
    var initFile: URL { configuration.appending(path: Programs.initName) }

    /// `nil` when there is no settings file.
    func readSettings() throws -> Data? {
        do {
            return try Data(contentsOf: settingsFile)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    /// Whether `writeSettings` can work. A file from Home Manager is a link to the Nix store.
    var canWriteSettings: Bool {
        let file = settingsFile.resolvingSymlinksInPath()
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return true }
        return files.isWritableFile(atPath: file.path)
            && files.isWritableFile(atPath: file.deletingLastPathComponent().path)
    }

    func writeSettings(_ data: Data) throws {
        try FileManager.default.createDirectory(
            at: configuration, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try Self.write(data, to: settingsFile)
    }

    private static func write(_ data: Data, to file: URL) throws {
        // An atomic write would replace a link, for example one to a folder with dotfiles.
        let file = file.resolvingSymlinksInPath()
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Moves a file over an older one. Unlike `FileManager`, it never deletes a directory.
    static func replace(_ older: URL, with file: URL) throws {
        guard unsafe rename(file.path, older.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Names this run of macOS. The start time does not, because it moves with the clock.
    static let bootSession: String = {
        var bytes = [UInt8](repeating: 0, count: 64)
        var size = bytes.count
        // The size matches the buffer.
        guard unsafe sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else {
            return ""
        }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }()
}

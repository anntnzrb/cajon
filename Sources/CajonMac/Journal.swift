import CajonCore
import Foundation

/// One call to macOS.
struct CallRecord: Codable, Equatable {
    let call: String
    let window: UInt32?
    let pid: Int32
    let result: String
    let ms: Double
}

/// One thing the manager did, and why. It holds no window titles.
struct Entry: Codable {
    let seq: Int
    let time: Date
    /// `shortcut`, `client`, `macos`, `menu`, or `manager`.
    let cause: String
    let trigger: String
    let result: String
    let ms: Double
    let active: String
    let previous: String?
    let focused: UInt32?
    let actions: [String]
    /// Present only for a client that asked for `--debug`, and in the file.
    var calls: [CallRecord]?
}

/// The last entries, in memory and in a file with a size limit.
final class Journal {
    private let file: URL
    private let limit: Int
    private(set) var entries: [Entry] = []
    private var size: Int

    /// Continues the numbering of the file, so a client can detect a gap after a restart.
    init(file: URL, limit: Int = 1_000_000) {
        self.file = file
        self.limit = limit
        let data = (try? Data(contentsOf: file)) ?? Data()
        size = data.count
        entries = data.split(separator: UInt8(ascii: "\n")).suffix(1_000).compactMap {
            // A line cut short by a crash is skipped.
            try? JSON.decoder.decode(Entry.self, from: $0)
        }
    }

    var nextNumber: Int { (entries.last?.seq ?? 0) + 1 }

    func append(_ entry: Entry) {
        entries.append(entry)
        if entries.count > 1_000 { entries.removeFirst(entries.count - 1_000) }
        do {
            try write(JSON.line(entry))
        } catch {
            // The journal is an aid. Losing it must not stop the manager.
            Log.error("cannot write the journal: \(error)")
        }
    }

    private func write(_ line: Data) throws {
        if size + line.count > limit {
            let older = file.appendingPathExtension("old")
            try? FileManager.default.removeItem(at: older)
            try FileManager.default.moveItem(at: file, to: older)
            size = 0
        }
        if size == 0 {
            try Data().write(to: file)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        size += line.count
    }
}

/// The one JSON format of the replies, the journal, and the saved state.
enum JSON {
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    /// The value on one line, with its line break.
    static func line(_ value: some Encodable) throws -> Data {
        try encoder.encode(value) + Data("\n".utf8)
    }
}

/// Messages for people, on standard error. `launchd` keeps them.
enum Log {
    static func error(_ message: String) {
        FileHandle.standardError.write(Data("cajon: \(message)\n".utf8))
    }
}

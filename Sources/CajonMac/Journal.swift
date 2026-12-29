import CajonProtocol
import Foundation

/// The last entries, in memory and in a file with a size limit.
final class Journal {
    private let file: URL
    private let limit: Int
    private(set) var entries: [Entry] = []
    private var size = 0
    /// A crash cut the last line of the file short, so the next entry must not continue it.
    private var isCut = false
    private var older: URL { file.appendingPathExtension("old") }

    /// Continues the numbering of the file, so a client can detect a gap after a restart.
    init(file: URL, limit: Int = 1_000_000) {
        self.file = file
        self.limit = limit
        let newline = UInt8(ascii: "\n")
        var data = Data()
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            // The first start.
        } catch {
            Log.error("cannot read the journal, so it moves to \(older.path): \(error)")
            try? Storage.replace(older, with: file)
        }
        size = data.count
        isCut = data.last.map { $0 != newline } ?? false
        let before = (try? Data(contentsOf: older)) ?? Data()
        let lines = before.split(separator: newline) + data.split(separator: newline)
        entries = lines.suffix(1_000).compactMap {
            // A line cut short by a crash is skipped.
            try? JSON.decoder.decode(Entry.self, from: $0)
        }
    }

    // A damaged file can have any number, and it must not end the program.
    var nextNumber: Int { (entries.last?.seq ?? 0) &+ 1 }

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

    private func write(_ entry: Data) throws {
        var line = isCut ? Data("\n".utf8) + entry : entry
        if size > 0, size + line.count > limit {
            try Storage.replace(older, with: file)
            size = 0
            line = entry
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
        isCut = false
    }
}

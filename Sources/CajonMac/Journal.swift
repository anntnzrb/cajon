import CajonProtocol
import Foundation

/// The last entries, in a file with a size limit.
final class Journal {
    private let file: URL
    private let limit: Int
    /// The number of the last entry, in the file or not.
    private var lastNumber = 0
    private var size = 0
    /// A crash cut the last line of the file short, so the next entry must not continue it.
    private var isCut = false
    /// The entries that could not be written, oldest first.
    private var unwritten: [Entry] = []
    private var older: URL { Self.older(than: file) }
    private static let newline = UInt8(ascii: "\n")
    private static let maxEntries = 1_000
    private static let maxUnwritten = 100

    /// Continues the numbering of the file, so a client can detect a gap after a restart.
    init(file: URL, limit: Int = 1_000_000) {
        self.file = file
        self.limit = limit
        var data = Data()
        do {
            data = try Data(contentsOf: file, options: .mappedIfSafe)
        } catch CocoaError.fileReadNoSuchFile {
            // The first start.
        } catch {
            Log.error("cannot read the journal, so it moves to \(older.path): \(error)")
            try? Storage.replace(older, with: file)
        }
        size = data.count
        isCut = data.last.map { $0 != Self.newline } ?? false
        if let last = Self.newestEntry(in: data) {
            lastNumber = last.seq
        } else if let last = Self.newestEntry(in: Self.read(older)) {
            lastNumber = last.seq
        }
    }

    // A damaged file can have any number, and it must not end the program.
    var nextNumber: Int { lastNumber &+ 1 }

    /// The last entries, oldest first, at most 1,000.
    func last(_ count: Int) -> [Entry] {
        let count = min(max(count, 0), Self.maxEntries)
        guard count > 0 else { return [] }
        let pending = Array(unwritten.suffix(count))
        let needed = count - pending.count
        var found: [Entry] = []
        if needed > 0 { found = Self.last(needed, in: file) }
        return found + pending
    }

    /// The last entries of a file and its older one, oldest first. It only reads, so it also works
    /// beside a manager, or without one.
    static func last(_ count: Int, in file: URL) -> [Entry] {
        var found = entries(in: read(file), newestFirst: count)
        if found.count < count {
            found += entries(in: read(older(than: file)), newestFirst: count - found.count)
        }
        return found.reversed()
    }

    private static func older(than file: URL) -> URL { file.appendingPathExtension("old") }

    /// The last 1,000 entries, oldest first.
    var entries: [Entry] { last(Self.maxEntries) }

    func append(_ entry: Entry) {
        lastNumber = entry.seq
        if !unwritten.isEmpty { flush() }
        guard unwritten.isEmpty else {
            keep(entry)
            return
        }
        do {
            try write(JSON.line(entry))
        } catch {
            // The journal is an aid. Losing it must not stop the manager.
            Log.error("cannot write the journal: \(error)")
            keep(entry)
        }
    }

    /// Writes the entries that failed before, in order.
    private func flush() {
        while let entry = unwritten.first {
            do {
                try write(JSON.line(entry))
                unwritten.removeFirst()
            } catch {
                Log.error("cannot write the journal: \(error)")
                return
            }
        }
    }

    private func keep(_ entry: Entry) {
        unwritten.append(entry)
        if unwritten.count > Self.maxUnwritten {
            unwritten.removeFirst(unwritten.count - Self.maxUnwritten)
        }
    }

    private func write(_ entry: Data) throws {
        // Someone can have deleted it.
        if size > 0, !FileManager.default.fileExists(atPath: file.path) { size = 0 }
        var line = isCut ? Data("\n".utf8) + entry : entry
        if size > 0, size + line.count > limit {
            try Storage.replace(older, with: file)
            size = 0
        }
        if size == 0 {
            isCut = false
            line = entry
            try Data().write(to: file)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        do {
            try handle.write(contentsOf: line)
        } catch {
            // The entry is written again later, so nothing of it may stay. If it does, the next one
            // must not continue it.
            do { try handle.truncate(atOffset: UInt64(size)) } catch { isCut = true }
            throw error
        }
        size += line.count
        isCut = false
    }

    /// The last valid entry in `data`, or none when every line is damaged.
    private static func newestEntry(in data: Data) -> Entry? {
        entries(in: data, newestFirst: 1).first
    }

    /// The newest valid entries in `data`, newest first, at most `count`.
    ///
    /// It gives up after many damaged lines, because the shortcuts wait meanwhile.
    private static func entries(in data: Data, newestFirst count: Int) -> [Entry] {
        guard count > 0, !data.isEmpty else { return [] }
        var result: [Entry] = []
        var end = data.endIndex
        if data[data.index(before: end)] == newline {
            end = data.index(before: end)
        }
        var damaged = 0
        while end > data.startIndex, result.count < count, damaged < maxEntries {
            let start: Data.Index
            if let index = data[..<end].lastIndex(of: newline) {
                start = data.index(after: index)
            } else {
                start = data.startIndex
            }
            if let entry = try? JSON.decoder.decode(Entry.self, from: data[start..<end]) {
                result.append(entry)
            } else {
                damaged += 1
            }
            end = start > data.startIndex ? data.index(before: start) : data.startIndex
        }
        return result
    }

    private static func read(_ file: URL) -> Data {
        guard Diagnostics.isRegular(file) else { return Data() }
        return (try? Data(contentsOf: file, options: .mappedIfSafe)) ?? Data()
    }
}

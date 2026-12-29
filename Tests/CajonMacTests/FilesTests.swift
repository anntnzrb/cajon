import CajonCore
import CajonProtocol
import Foundation
import Testing

@testable import CajonMac

/// The files and the socket. These run without a desktop session.
final class FilesTests {
    // Short, because a socket path is limited to 103 bytes.
    private let directory = URL(filePath: "/tmp/cajon-\(UInt32.random(in: 0 ... .max))")
    private var storage: Storage { Storage(directory: directory) }

    init() throws {
        try storage.prepare()
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func aSavedStateIsReadBackAndPrivate() throws {
        let frame = Frame(x: 1.5, y: -2, width: 300, height: 200)
        let first = Layout([Display(id: "a", frame: frame)])
        let second = Layout([Display(id: "b", frame: frame)])
        var places = Places()
        places.remember([WindowID(rawValue: 1): frame], in: first)
        places.remember([WindowID(rawValue: 1): frame], in: second)
        let saved = SavedState(
            bootTime: 7, active: "web", previous: nil,
            windows: [.init(id: 1, pid: 2, workspace: "4", parked: true)],
            places: SavedState.layouts(of: places),
            unfinishedStarts: [Date(timeIntervalSince1970: 1_000)])
        try storage.save(saved)
        #expect(storage.load() == saved)
        #expect(storage.load()?.savedPlaces == places)
        #expect(try permissions("state.json") == 0o600)
        #expect(try permissions("") == 0o700)
    }

    @Test func aDamagedStateIsKeptAside() throws {
        let file = directory.appending(path: "state.json")
        try Data("{".utf8).write(to: file)
        #expect(storage.load() == nil)
        let copy = directory.appending(path: "state.damaged.json")
        #expect(try Data(contentsOf: copy) == Data("{".utf8))
    }

    @Test func theJournalContinuesAfterARestartAndSkipsACutLine() throws {
        let journal = Journal(file: storage.journal)
        journal.append(entry(journal.nextNumber))
        journal.append(entry(journal.nextNumber))
        let handle = try FileHandle(forWritingTo: storage.journal)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"seq":3,"#.utf8))
        try handle.close()
        #expect(Journal(file: storage.journal).nextNumber == 3)
        #expect(try permissions("journal.jsonl") == 0o600)
    }

    @Test func theJournalStaysSmall() throws {
        let journal = Journal(file: storage.journal, limit: 2_000)
        for _ in 0..<200 { journal.append(entry(journal.nextNumber)) }
        for name in ["journal.jsonl", "journal.jsonl.old"] {
            let data = try Data(contentsOf: directory.appending(path: name))
            #expect(data.count <= 2_000)
        }
        #expect(journal.nextNumber == 201)
    }

    @Test func aClientGetsAReplyLargerThanTheSocketBuffer() async throws {
        let reply = Data(repeating: UInt8(ascii: "x"), count: 300_000) + Data("\n".utf8)
        let server = try ControlServer(path: storage.socket) { request, client in
            client.finish(request == .success(.state) ? reply : Data())
        }
        defer { server.stop() }
        #expect(try permissions("control.sock") == 0o600)
        #expect(try await ask(Request.state.http.data, at: storage.socket) == reply)
    }

    @Test func aSecondServerIsRefused() throws {
        let server = try ControlServer(path: storage.socket) { _, _ in }
        defer { server.stop() }
        let error = #expect(throws: SocketError.self) {
            try ControlServer(path: self.storage.socket) { _, _ in }
        }
        #expect(error?.code == EADDRINUSE)
    }

    @Test func aSocketLeftByACrashIsReplaced() async throws {
        let descriptor = try LocalSocket.listen(at: storage.socket)
        close(descriptor)
        let server = try ControlServer(path: storage.socket) { _, client in
            client.finish(Data("ok\n".utf8))
        }
        defer { server.stop() }
        #expect(
            try await ask(Request.state.http.data, at: storage.socket) == Data("ok\n".utf8))
    }

    @Test func textThatIsNotHTTPIsRefusedAtOnce() async throws {
        let server = try ControlServer(path: storage.socket) { request, client in
            client.finish(request == .failure(.badRequest) ? Data("refused\n".utf8) : Data())
        }
        defer { server.stop() }
        let reply = try await ask(Data("workspace 4\n".utf8), at: storage.socket)
        #expect(reply == Data("refused\n".utf8))
    }

    @Test func everyKeyHasItsOwnNumber() {
        #expect(Set(Shortcut.keyCodes.keys) == Shortcut.keys)
        #expect(Set(Shortcut.keyCodes.values).count == Shortcut.keys.count)
    }

    @Test func theSettingsAreReadBackAndPrivate() throws {
        #expect(storage.loadSettings() == nil)
        try storage.save(SettingsText(.standard))
        #expect(storage.loadSettings() == SettingsText(.standard))
        #expect(try permissions("settings.json") == 0o600)
    }

    private func permissions(_ name: String) throws -> Int? {
        let path = name.isEmpty ? directory : directory.appending(path: name)
        let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
        return attributes[.posixPermissions] as? Int
    }

    private func entry(_ number: Int) -> Entry {
        Entry(
            seq: number, time: .now, cause: "client", trigger: "workspace 2", result: "ok", ms: 1,
            active: "2", previous: "1", focused: nil, actions: [], calls: [])
    }

    /// Asks from another thread, because the server answers on this one.
    @concurrent
    private nonisolated func ask(_ request: Data, at path: String) async throws -> Data {
        let descriptor = try LocalSocket.connect(to: path)
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: request)
        return HTTPResponse.split(try handle.readToEnd() ?? Data())?.body ?? Data()
    }
}

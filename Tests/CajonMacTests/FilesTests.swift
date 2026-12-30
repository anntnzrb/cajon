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
            bootSession: "7D4BB369", active: "web", previous: nil, main: "1",
            windows: [.init(id: 1, pid: 2, workspace: "4", parked: true, unplaced: true)],
            places: SavedState.layouts(of: places),
            unfinishedStarts: [Date(timeIntervalSince1970: 1_000)])
        try storage.save(saved)
        #expect(storage.load() == saved)
        #expect(storage.load()?.savedPlaces == places)
        #expect(try permissions("state.json") == 0o600)
        #expect(try permissions("") == 0o700)
    }

    @Test func anEditedSettingsFileIsReadStrictly() throws {
        #expect(try storage.readSettings() == nil)
        let text = SettingsText(.standard)
        try storage.save(text)
        #expect(try storage.readSettings() == text)
        for wrong in [
            #"{"rules": {}, "shortcuts": {"option+b": "dance"}}"#,
            #"{"rules": {}, "shortcuts": {"option+b": null}}"#, "{", "",
        ] {
            try Data(wrong.utf8).write(to: storage.settingsFile)
            #expect(throws: (any Error).self, "\(wrong)") { try storage.readSettings() }
            // The person still has to correct it.
            #expect(try Data(contentsOf: storage.settingsFile) == Data(wrong.utf8))
        }
    }

    /// The parked windows of the first release return after an update.
    @Test func theStateOfVersion010IsReadable() throws {
        let line = """
            {"active":"3","boot_session":"7D4BB369","places":[{"displays":[{"frame":{"height":956,\
            "width":1470,"x":0,"y":0},"id":"a"}],"places":[{"frame":{"height":922,"width":1470,\
            "x":0,"y":34},"window":7}]}],"previous":"2","unfinished_starts":[],\
            "windows":[{"id":7,"parked":true,"pid":1,"workspace":"0"}]}
            """
        try Data(line.utf8).write(to: storage.directory.appending(path: "state.json"))
        let saved = try #require(storage.load())
        #expect(saved.main == nil)
        #expect(saved.windows.first?.parked == true)
        let place = saved.savedPlaces.layouts.first?.frames[WindowID(rawValue: 7)]
        #expect(place == Frame(x: 0, y: 34, width: 1470, height: 922))
    }

    @Test func theRunOfMacOSHasAName() {
        #expect(UUID(uuidString: Storage.bootSession) != nil)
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
        let next = Journal(file: storage.journal)
        #expect(next.nextNumber == 3)
        next.append(entry(next.nextNumber))
        #expect(Journal(file: storage.journal).entries.map(\.seq) == [1, 2, 3])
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
        // Both files count after a restart.
        let read = Journal(file: storage.journal, limit: 2_000).entries.map(\.seq)
        #expect(read.last == 200)
        #expect(read.count > 5)
        #expect(read == Array((201 - read.count)...200))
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

    @Test func settingsThatCannotBeReadAreKeptAside() throws {
        try storage.save(SettingsText(.standard))
        let file = directory.appending(path: "settings.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        #expect(storage.loadSettings() == nil)
        try storage.save(SettingsText(.standard))
        let copy = directory.appending(path: "settings.damaged.json")
        #expect(FileManager.default.fileExists(atPath: copy.path))
    }

    /// `docs/configuration.md` promises both, because a person can edit the file.
    @Test func aMistakeInTheSettingsLosesAsLittleAsPossible() throws {
        let file = directory.appending(path: "settings.json")
        try Data(#"{"rules":{"a.b":"web","a.c":"WEB"},"shortcuts":{}}"#.utf8).write(to: file)
        let settings = try #require(storage.loadSettings()).applied(to: .standard)
        #expect(settings.rules.mapValues(\.name) == ["a.b": "web"])
        #expect(settings.shortcuts.isEmpty)

        try Data(#"{"rules":{},"shortcuts":{"option+tab":null}}"#.utf8).write(to: file)
        #expect(storage.loadSettings() == nil)
        let copy = directory.appending(path: "settings.damaged.json")
        #expect(FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func aFolderInTheWayIsNotDeleted() throws {
        let folder = directory.appending(path: "state.damaged.json/notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appending(path: "state.json"))
        #expect(storage.load() == nil)
        #expect(FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aFileInPlaceOfTheSocketIsNotDeleted() throws {
        try Data("notes".utf8).write(to: URL(filePath: storage.socket))
        #expect(throws: SocketError.self) {
            try ControlServer(path: self.storage.socket) { _, _ in }
        }
        #expect(try Data(contentsOf: URL(filePath: storage.socket)) == Data("notes".utf8))
    }

    @Test func aClientThatOnlyListensStillGetsAWholeLongReply() async throws {
        let reply = Data(repeating: UInt8(ascii: "x"), count: 5_000_000)
        let server = try ControlServer(path: storage.socket) { _, client in client.finish(reply) }
        defer { server.stop() }
        let received = try await ask(
            Request.state.http.data, at: storage.socket, closesItsSide: true)
        #expect(received.count == reply.count)
    }

    /// macOS ends the program when a descriptor closes while a source still watches it.
    @Test func aConnectionClosesOnlyAfterMacOSStopsWatchingIt() async throws {
        var isOpen = false
        let server = try ControlServer(path: storage.socket) { _, client in
            client.finish(Data("ok\n".utf8))
            isOpen = fcntl(client.descriptor, F_GETFD) != -1
        }
        defer { server.stop() }
        // The reply ends when the connection closes.
        #expect(
            try await ask(Request.state.http.data, at: storage.socket) == Data("ok\n".utf8))
        #expect(isOpen)
    }

    @Test func aSecondServerIsRefusedEvenWhenTheSocketDoesNotAnswer() throws {
        let server = try ControlServer(path: storage.socket) { _, _ in }
        defer { server.stop() }
        #expect(unsafe chmod(storage.socket, 0) == 0)
        let error = #expect(throws: SocketError.self) {
            try ControlServer(path: self.storage.socket) { _, _ in }
        }
        #expect(error?.code == EADDRINUSE)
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

    /// Some window managers, such as yabai, are not apps.
    @Test func aProgramWithoutAnAppBundleIsFound() {
        // The program that runs the tests has no bundle either.
        #expect(System.processNames().contains(ProcessInfo.processInfo.processName))
    }

    @Test func theSettingsAreReadBackAndPrivate() throws {
        #expect(storage.loadSettings() == nil)
        try storage.save(SettingsText(.standard))
        #expect(storage.loadSettings() == SettingsText(.standard))
        #expect(try permissions("settings.json") == 0o600)
    }

    @Test func aChangeOfDeclaredSettingsIsNotSaved() throws {
        try storage.save(SettingsText(.standard))
        let manager = Manager(
            environment: .init(
                storage: storage, settings: .standard, applications: { [] }, frontmost: { nil },
                isTrusted: { false }, otherManager: { nil }, isLocked: { false }, leaveFocus: {}))
        manager.start()
        let app = try #require(AppID("test.app"))
        let declared = directory.appending(path: "declared.json")
        try Data(#"{"rules": {"other.app": "2"}, "shortcuts": {}}"#.utf8).write(to: declared)
        try manager.declare(declared)
        try manager.change(.rule(app, Workspace("web")), trigger: "test")
        #expect(manager.settings.rules["test.app"]?.name == "web")
        #expect(storage.loadSettings() == SettingsText(.standard))
        // Reading the file again undoes the change.
        try manager.reload(cause: "client", trigger: "reload")
        #expect(manager.settings.rules.mapValues(\.name) == ["other.app": "2"])
    }

    @Test func everyRefusedChangeHasItsReason() {
        for error in ChangeError.allCases {
            #expect(Refusal.Reason(rawValue: error.rawValue) != nil, "\(error)")
        }
    }

    /// Home Manager can link a file from the Nix store, where nothing can be written.
    @Test func aReadOnlySettingsFileStaysAsItIs() throws {
        let store = directory.appending(path: "store")
        let file = store.appending(path: "settings.json")
        let link = directory.appending(path: "settings.json")
        let files = FileManager.default
        try files.createDirectory(at: store, withIntermediateDirectories: true)
        try JSON.line(SettingsText(.standard)).write(to: file)
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.path) }
        try files.createSymbolicLink(at: link, withDestinationURL: file)
        let manager = Manager(
            environment: .init(
                storage: storage, settings: .standard, applications: { [] }, frontmost: { nil },
                isTrusted: { false }, otherManager: { nil }, isLocked: { false }, leaveFocus: {}))
        manager.start()
        let app = try #require(AppID("test.app"))
        #expect(throws: ChangeError.notSaved) {
            try manager.change(.rule(app, Workspace("web")), trigger: "test")
        }
        #expect(manager.settings.rules["test.app"] == nil)
        #expect(try files.destinationOfSymbolicLink(atPath: link.path) == file.path)
        #expect(storage.loadSettings() == SettingsText(.standard))
    }

    private func permissions(_ name: String) throws -> Int? {
        let path = name.isEmpty ? directory : directory.appending(path: name)
        let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
        return attributes[.posixPermissions] as? Int
    }

    private func entry(_ number: Int) -> Entry {
        Entry(
            seq: number, time: .now, cause: "client", trigger: "workspace 2", result: "ok", ms: 1,
            active: "2", previous: "1", focused: nil, displays: nil, actions: [],
            calls: [])
    }

    /// Asks from another thread, because the server answers on this one.
    @concurrent
    private nonisolated func ask(
        _ request: Data, at path: String, closesItsSide: Bool = false
    ) async throws -> Data {
        let descriptor = try LocalSocket.connect(to: path)
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: request)
        if closesItsSide { shutdown(descriptor, SHUT_WR) }
        return HTTPResponse.split(try handle.readToEnd() ?? Data())?.body ?? Data()
    }
}

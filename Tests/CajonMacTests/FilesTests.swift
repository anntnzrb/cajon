import CajonCore
import CajonProtocol
import Foundation
import Testing

@testable import CajonMac

/// The files and the socket. These run without a desktop session.
final class FilesTests {
    // Short, because a socket path is limited to 103 bytes.
    private let directory = URL(filePath: "/tmp/cajon-\(UInt32.random(in: 0 ... .max))")
    private var storage: Storage {
        Storage(directory: directory, configuration: directory.appending(path: "config"))
    }

    private let testApp: AppID
    private let web: Workspace

    init() throws {
        testApp = try #require(AppID("test.app"))
        web = try #require(Workspace("web"))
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

    /// A manager that waits for the permission. The settings work also then.
    private func waitingManager() -> Manager {
        let manager = Manager(
            environment: .init(
                storage: storage, settings: .standard, applications: { [] }, frontmost: { nil },
                isTrusted: { false }, otherManager: { nil }, isLocked: { false },
                keyboardLayout: { "test layout" }, leaveFocus: {}))
        manager.start()
        return manager
    }

    private func write(_ text: String) throws {
        try storage.writeSettings(Data(text.utf8))
    }

    private var written: String {
        get throws { String(decoding: try Data(contentsOf: storage.settingsFile), as: UTF8.self) }
    }

    @Test func aFileWithAMistakeIsNotUsedAndStaysAsItIs() throws {
        for wrong in [
            #"{"rules": {"a.b": "web"}, "shortcuts": {"option+b": "dance"}}"#,
            #"{"rule": {}}"#, "{", "",
        ] {
            try write(wrong)
            let manager = waitingManager()
            #expect(manager.settings == .standard, "\(wrong)")
            #expect(manager.diagnose().problems.map(\.code).contains("invalid_settings"))
            #expect(throws: (any Error).self) {
                try manager.reload(cause: "client", trigger: "reload")
            }
            // A change works, and does not replace what the person still has to correct.
            #expect(try manager.change(.rule(testApp, web), trigger: "test") == .edited)
            #expect(manager.settings.rules["test.app"] == web)
            #expect(try written == wrong)
        }
    }

    @Test func aChangeCreatesTheFileWithOnlyTheDifference() throws {
        let manager = waitingManager()
        #expect(manager.settingsReport().persistent)
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == nil)
        let tab = try #require(Shortcut("option+tab"))
        try manager.change(.shortcut(tab, nil), trigger: "test")
        #expect(
            try written == """
                {
                  "rules": {
                    "test.app": "web"
                  },
                  "shortcuts": {
                    "option+tab": null
                  }
                }

                """)
        #expect(try permissions("config/settings.json") == 0o600)
        #expect(waitingManager().settings == manager.settings)
    }

    @Test func aCommentIsNeverErased() throws {
        let text = "{\n  // Work\n  \"rules\": {\"other.app\": \"2\"},\n}\n"
        try write(text)
        let manager = waitingManager()
        #expect(manager.settings.rules["other.app"]?.name == "2")
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == .comments)
        #expect(manager.settings.rules["test.app"] == web)
        #expect(try written == text)
        try manager.reload(cause: "client", trigger: "reload")
        #expect(manager.settings.rules["test.app"] == nil)
    }

    @Test func anEditThatNobodyReadIsNotLost() throws {
        try write("{}")
        let manager = waitingManager()
        let edit = #"{"rules": {"other.app": "2"}}"#
        try write(edit)
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == .edited)
        #expect(try written == edit)
        try manager.reload(cause: "client", trigger: "reload")
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == nil)
        #expect(waitingManager().settings.rules.count == 2)
    }

    @Test func whatInitChangesIsNotSavedLater() throws {
        let manager = waitingManager()
        let other = try #require(AppID("other.app"))
        #expect(
            try manager.change(.rule(testApp, web), trigger: "test", isFromInit: true) == .`init`)
        #expect(try manager.change(.rule(other, web), trigger: "test") == nil)
        #expect(manager.settings.rules.count == 2)
        #expect(waitingManager().settings.rules.keys.sorted() == ["other.app"])
    }

    /// The commands cannot add one, so they also must not lose one.
    @Test func aProgramOfAShortcutStaysInTheFile() throws {
        try write(#"{"shortcuts": {"option+return": "run open -a \"My App\""}}"#)
        let manager = waitingManager()
        try manager.change(.rule(testApp, web), trigger: "test")
        let key = try #require(Shortcut("option+return"))
        #expect(waitingManager().settings.shortcuts[key] == .program(#"open -a "My App""#))
    }

    @Test func theFileToEditExists() throws {
        let file = try waitingManager().settingsFileToEdit()
        #expect(file == storage.settingsFile)
        #expect(try SettingsFile.read(Data(contentsOf: file)) == .standard)
    }

    // MARK: - Without a manager

    private var stoppedReport: String {
        StoppedManager.report(
            "connect: No such file or directory", storage: storage,
            log: directory.appending(path: "cajon.log"))
    }

    /// The names, the contents, and the dates of all files.
    private func snapshot() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: directory.path).sorted().map { name in
            let file = directory.appending(path: name)
            let values = try FileManager.default.attributesOfItem(atPath: file.path)
            let content = (try? Data(contentsOf: file))?.base64EncodedString() ?? ""
            return "\(name) \(values[.modificationDate] ?? "") \(content)"
        }
    }

    @Test func aReportWithoutAManagerSaysWhyItCannotStart() throws {
        // A manager that parked a window was killed, and something is where the socket belongs.
        let frame = Frame(x: 10, y: 20, width: 300, height: 200)
        let layout = Layout([Display(id: "a", frame: frame)])
        var places = Places()
        places.remember([WindowID(rawValue: 7): frame], in: layout)
        // The displays changed since, and the window has no place there yet.
        places.remember([:], in: Layout([Display(id: "b", frame: frame)]))
        try storage.save(
            SavedState(
                bootSession: Storage.bootSession, active: "1", previous: nil, main: "1",
                windows: [.init(id: 7, pid: 2, workspace: "web", parked: true)],
                places: SavedState.layouts(of: places),
                unfinishedStarts: [Date(timeIntervalSince1970: 1_000)]))
        let journal = Journal(file: storage.journal)
        journal.append(entry(journal.nextNumber))
        try FileManager.default.createDirectory(
            atPath: storage.socket, withIntermediateDirectories: false)
        let error = #expect(throws: SocketError.self) {
            try ControlServer(path: self.storage.socket) { _, _ in }
        }
        let line = Runner.startFailure(try #require(error), in: storage)
        #expect(
            line
                == "cannot start: bind: File exists. It uses \(storage.socket) and \(storage.socket).lock"
        )
        try Data("error: \(line)\n".utf8).write(to: directory.appending(path: "cajon.log"))

        let before = try snapshot()
        let text = stoppedReport
        #expect(try snapshot() == before)
        for part in [
            "- Connection to the manager: connect: No such file or directory\n",
            "- Starts without a normal quit yet: 1970-01-01T00:16:40Z\n",
            "- Saved state: from this run of macOS\n",
            "\(storage.socket), a folder, mode ",
            "7: workspace web, parked, last known at 10 20 300 200\n",
            "error: cannot start: bind: File exists. It uses \(storage.socket) and ",
            "The last 1 of 1",
        ] {
            #expect(text.contains(part), "\(part)")
        }
    }

    @Test func aReportWithoutAManagerLeavesDamagedFilesAlone() throws {
        try Data("{".utf8).write(to: directory.appending(path: "state.json"))
        try Data("x\n".utf8).write(to: storage.journal)
        let before = try snapshot()
        let text = stoppedReport
        #expect(text.contains("- Saved state: state.json cannot be read"))
        // Nobody knows, so it must not say that there are none.
        #expect(text.contains("- Starts without a normal quit yet: unknown\n"))
        #expect(text.contains("from this:\n\n````text\nunknown\n"))
        #expect(try snapshot() == before)
    }

    /// Reading a pipe would wait forever.
    @Test func aReportWithoutAManagerReadsOnlyFiles() throws {
        for name in ["state.json", "journal.jsonl", "journal.jsonl.old", "cajon.log"] {
            #expect(unsafe mkfifo(directory.appending(path: name).path, 0o600) == 0)
        }
        #expect(stoppedReport.contains("- Saved state: none that can be read\n"))
    }

    @Test func aReportWithoutAManagerWorksBeforeTheFirstStart() throws {
        try FileManager.default.removeItem(at: directory)
        #expect(stoppedReport.contains("\(storage.socket), which does not exist\n"))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func theDiagnosticsFitInAReport() throws {
        let journal = Journal(file: storage.journal)
        for _ in 0..<900 { journal.append(entry(journal.nextNumber)) }
        let text = waitingManager().diagnostics()
        #expect(text.count <= Diagnostics.limit)
        #expect(text.count > Diagnostics.limit / 2)
        for part in [
            "Problems", "Settings", "State", "Windows", "Apps", "Crashes", "Log", "Events",
        ] {
            #expect(text.contains("## \(part)\n"), "\(part)")
        }
        #expect(text.contains("- Keyboard layout: test layout\n"))
        #expect(!text.contains(URL.homeDirectory.path))
        // The newest changes matter most.
        #expect(text.contains("\"seq\":\(journal.nextNumber - 1)"))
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
        #expect(next.last(10).map(\.seq) == [1, 2])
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

    @Test func anEmptyOrMissingJournalStartsAtOne() throws {
        let missing = Journal(file: storage.journal)
        #expect(missing.nextNumber == 1)
        #expect(missing.last(10).isEmpty)
        #expect(missing.entries.isEmpty)

        try Data().write(to: storage.journal)
        let empty = Journal(file: storage.journal)
        #expect(empty.nextNumber == 1)
        #expect(empty.last(10).isEmpty)
        empty.append(entry(empty.nextNumber))
        #expect(empty.nextNumber == 2)
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1])
    }

    @Test func askingForMoreEntriesThanExistReturnsThemAll() throws {
        let journal = Journal(file: storage.journal)
        for _ in 0..<3 { journal.append(entry(journal.nextNumber)) }
        #expect(journal.last(0).isEmpty)
        #expect(journal.last(3).map(\.seq) == [1, 2, 3])
        #expect(journal.last(10).map(\.seq) == [1, 2, 3])
        #expect(journal.last(2).map(\.seq) == [2, 3])
    }

    @Test func onlyDamagedLinesAreSkipped() throws {
        try Data("{not json\n{\"seq\":9,".utf8).write(to: storage.journal)
        let journal = Journal(file: storage.journal)
        #expect(journal.nextNumber == 1)
        #expect(journal.last(10).isEmpty)
        #expect(journal.entries.isEmpty)
        journal.append(entry(journal.nextNumber))
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1])
    }

    @Test func aDamagedLineDoesNotReduceTheCount() throws {
        let older = storage.journal.appendingPathExtension("old")
        var old = Data()
        for number in 1...3 { old += try JSON.line(entry(number)) }
        try old.write(to: older)
        var current = try JSON.line(entry(4))
        current += Data("not json\n".utf8)
        current += try JSON.line(entry(5))
        current += Data("{\"seq\":6,".utf8)
        try current.write(to: storage.journal)
        let journal = Journal(file: storage.journal)
        #expect(journal.nextNumber == 6)
        #expect(journal.last(10).map(\.seq) == [1, 2, 3, 4, 5])
        #expect(journal.last(4).map(\.seq) == [2, 3, 4, 5])
        #expect(journal.last(3).map(\.seq) == [3, 4, 5])
        #expect(journal.last(2).map(\.seq) == [4, 5])
    }

    @Test func theNewestEntryIsFoundInTheOlderFileAfterARotation() throws {
        let journal = Journal(file: storage.journal)
        journal.append(entry(journal.nextNumber))
        journal.append(entry(journal.nextNumber))
        // A crash right after a rotation leaves the entries only in the older file.
        try FileManager.default.moveItem(
            at: storage.journal, to: storage.journal.appendingPathExtension("old"))
        let next = Journal(file: storage.journal)
        #expect(next.nextNumber == 3)
        #expect(next.last(10).map(\.seq) == [1, 2])
        #expect(next.last(1).map(\.seq) == [2])
        // Also when the new file has only damaged lines.
        try Data("garbage".utf8).write(to: storage.journal)
        let damaged = Journal(file: storage.journal)
        #expect(damaged.nextNumber == 3)
        #expect(damaged.last(10).map(\.seq) == [1, 2])
        damaged.append(entry(damaged.nextNumber))
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1, 2, 3])
    }

    @Test func entriesThatCannotBeWrittenStayUntilTheyCan() throws {
        let journal = Journal(file: storage.journal)
        journal.append(entry(journal.nextNumber))
        journal.append(entry(journal.nextNumber))
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o444], ofItemAtPath: storage.journal.path)
        journal.append(entry(journal.nextNumber))
        journal.append(entry(journal.nextNumber))
        #expect(journal.nextNumber == 5)
        #expect(journal.last(10).map(\.seq) == [1, 2, 3, 4])
        #expect(journal.last(3).map(\.seq) == [2, 3, 4])
        #expect(journal.last(2).map(\.seq) == [3, 4])
        #expect(journal.last(1).map(\.seq) == [4])
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1, 2])
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: storage.journal.path)
        journal.append(entry(journal.nextNumber))
        #expect(journal.last(10).map(\.seq) == [1, 2, 3, 4, 5])
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1, 2, 3, 4, 5])
        #expect(try permissions("journal.jsonl") == 0o600)
    }

    @Test func aDeletedJournalStartsAgain() throws {
        let journal = Journal(file: storage.journal)
        journal.append(entry(journal.nextNumber))
        try FileManager.default.removeItem(at: storage.journal)
        journal.append(entry(journal.nextNumber))
        journal.append(entry(journal.nextNumber))
        #expect(journal.last(10).map(\.seq) == [2, 3])
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [2, 3])
        #expect(try permissions("journal.jsonl") == 0o600)
    }

    @Test func aJournalDeletedBeforeItsRotationStartsAgain() throws {
        let size = try JSON.line(entry(1)).count
        let journal = Journal(file: storage.journal, limit: size + 5)
        journal.append(entry(journal.nextNumber))
        try FileManager.default.removeItem(at: storage.journal)
        journal.append(entry(journal.nextNumber))
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [2])
    }

    /// The shortcuts wait while it reads, so a file full of damaged lines must not take long.
    @Test func manyDamagedLinesEndTheSearch() throws {
        let damaged = Data(String(repeating: "!\n", count: 1_000).utf8)
        try (JSON.line(entry(1)) + damaged).write(to: storage.journal)
        #expect(Journal(file: storage.journal).last(10).isEmpty)
        try (JSON.line(entry(1)) + damaged.dropLast(2)).write(to: storage.journal)
        #expect(Journal(file: storage.journal).last(10).map(\.seq) == [1])
    }

    @Test func onlyTheLastHundredUnwrittenEntriesAreKept() throws {
        let journal = Journal(file: storage.journal)
        try Data().write(to: storage.journal)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o444], ofItemAtPath: storage.journal.path)
        for _ in 0..<150 { journal.append(entry(journal.nextNumber)) }
        #expect(journal.nextNumber == 151)
        #expect(journal.last(1_000).map(\.seq) == Array(51...150))
    }

    @Test func aVeryLongShortcutDoesNotMakeTheDiagnosticsTooLong() throws {
        let line = String(repeating: "x", count: 70_000)
        try write(#"{"shortcuts": {"option+return": "run \#(line)"}}"#)
        let text = waitingManager().diagnostics()
        #expect(text.count <= Diagnostics.limit)
        #expect(text.contains("The rest is cut"))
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

    @Test func aFileThatCannotBeReadStaysAsItIs() throws {
        try write("{}")
        let file = storage.settingsFile
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let manager = waitingManager()
        #expect(manager.diagnose().problems.map(\.code).contains("invalid_settings"))
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == .readOnly)
        #expect(try permissions("config/settings.json") == 0)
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

    @Test func aChangeOfDeclaredSettingsIsNotSaved() throws {
        try write("{}")
        let manager = waitingManager()
        let declared = directory.appending(path: "declared.json")
        try Data(#"{"rules": {"other.app": "2"}}"#.utf8).write(to: declared)
        try manager.declare(declared)
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == .declared)
        #expect(manager.settings.rules["test.app"]?.name == "web")
        #expect(manager.settingsReport().file == declared.path)
        #expect(try written == "{}")
        // Reading the file again undoes the change.
        try manager.reload(cause: "client", trigger: "reload")
        #expect(manager.settings.rules.mapValues(\.name) == ["other.app": "2"])
    }

    @Test func everyRefusedChangeHasItsReason() {
        for error in ChangeError.allCases {
            #expect(Refusal.Reason(rawValue: error.rawValue) != nil, "\(error)")
        }
    }

    /// Home Manager links a file from the Nix store, where nothing can be written.
    @Test func aReadOnlySettingsFileStaysAsItIs() throws {
        let store = directory.appending(path: "store")
        let file = store.appending(path: "settings.json")
        let files = FileManager.default
        try files.createDirectory(at: store, withIntermediateDirectories: true)
        try files.createDirectory(at: storage.configuration, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: file)
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: store.path)
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.path) }
        let link = storage.settingsFile
        try files.createSymbolicLink(at: link, withDestinationURL: file)
        let manager = waitingManager()
        #expect(manager.settingsReport().unsaved == .readOnly)
        #expect(try manager.change(.rule(testApp, web), trigger: "test") == .readOnly)
        #expect(manager.settings.rules["test.app"] == web)
        #expect(try files.destinationOfSymbolicLink(atPath: link.path) == file.path)
        #expect(try written == "{}")
    }

    @Test func aWritableLinkIsFollowed() throws {
        let file = directory.appending(path: "dotfiles.json")
        let files = FileManager.default
        try files.createDirectory(at: storage.configuration, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: file)
        try files.createSymbolicLink(at: storage.settingsFile, withDestinationURL: file)
        #expect(try waitingManager().change(.rule(testApp, web), trigger: "test") == nil)
        #expect(
            try files.destinationOfSymbolicLink(atPath: storage.settingsFile.path) == file.path)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("test.app"))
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

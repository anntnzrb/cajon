import CajonCore
import CajonProtocol
import Foundation
import Testing

@testable import CajonMac

/// Looking for another window manager, without a desktop session.
final class OtherManagerTests {
    private let directory = URL(filePath: "/tmp/cajon-other-\(UInt32.random(in: 0 ... .max))")
    private var storage: Storage {
        Storage(directory: directory, configuration: directory.appending(path: "config"))
    }

    init() throws {
        try storage.prepare()
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func manager(
        trusted: @escaping () -> Bool, other: @escaping () -> String?,
        isLocked: @escaping () -> Bool = { false }
    ) -> Manager {
        Manager(
            environment: .init(
                storage: storage, settings: .standard, applications: { [] }, frontmost: { nil },
                isTrusted: trusted, otherManager: other, isLocked: isLocked,
                keyboardLayout: { "test layout" }, leaveFocus: {}))
    }

    /// The 5-second check does not look for another manager while cajon manages, but it
    /// checks the permission, and looks before it starts to manage.
    @Test func aQuickLookLeavesOtherManagersAloneUntilStandby() {
        var isTrusted = false
        var other: String? = "AeroSpace"
        var looks = 0
        let manager = manager(
            trusted: { isTrusted },
            other: {
                looks += 1
                return other
            }, isLocked: { true })
        manager.start()
        #expect(looks == 0)
        manager.evaluate(lookingForOtherManager: false)
        #expect(looks == 0)
        #expect(manager.standby == .noPermission)
        // Once the permission is there, it looks before it starts to manage.
        isTrusted = true
        manager.evaluate(lookingForOtherManager: false)
        #expect(looks == 1)
        #expect(manager.standby == .otherManager("AeroSpace"))
        // While it waits for another manager, it keeps looking without being asked.
        manager.evaluate(lookingForOtherManager: false)
        #expect(looks == 2)
        #expect(manager.standby == .otherManager("AeroSpace"))
        other = "yabai"
        manager.evaluate(lookingForOtherManager: false)
        #expect(looks == 3)
        #expect(manager.standby == .otherManager("yabai"))
        manager.stop()
    }

    /// Three crashes in a minute keep it waiting, even when no other manager runs.
    @Test func repeatedCrashesKeepWaitingEvenWithoutAnotherManager() throws {
        let now = Date.now
        try storage.save(
            SavedState(
                bootSession: Storage.bootSession, active: "1", previous: nil, main: nil,
                windows: [],
                places: [], unfinishedStarts: [now, now, now]))
        var looks = 0
        let manager = manager(
            trusted: { true },
            other: {
                looks += 1
                return nil
            }, isLocked: { true })
        manager.start()
        #expect(manager.standby == .repeatedCrashes)
        #expect(looks == 1)
        // The quick check leaves the stopped manager alone.
        manager.evaluate(lookingForOtherManager: false)
        #expect(looks == 1)
        #expect(manager.standby == .repeatedCrashes)
        manager.stop()
    }

    /// Some managers have no app bundle, so only their process shows them.
    @Test func aProgramWithoutAnAppIsListed() throws {
        let program = Process()
        program.executableURL = URL(filePath: "/bin/sleep")
        program.arguments = ["60"]
        try program.run()
        defer { program.terminate() }
        #expect(System.processNames().contains("sleep"))
    }

    /// A manager that ended does not fight over windows, even before its parent asks for its result.
    @Test func aProgramThatEndedIsNotListed() throws {
        let name = "cajon-ended"
        let program = directory.appending(path: name)
        // A copy, because macOS gives a link the name of its target.
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: program)
        var pid: pid_t = 0
        var arguments: [UnsafeMutablePointer<CChar>?] = unsafe [strdup(name), nil]
        defer { unsafe free(arguments[0]) }
        try #require(unsafe posix_spawn(&pid, program.path, nil, nil, &arguments, nil) == 0)
        defer { waitpid(pid, nil, 0) }
        var info = unsafe siginfo_t()
        try #require(unsafe waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) == 0)
        #expect(!System.processNames().contains(name))
    }
}

import Foundation
import Testing

@testable import CajonMac

/// The programs that cajon starts for shortcuts and for init. These run without a desktop.
final class ProgramsTests {
    private let directory = URL(filePath: "/tmp/cajon-programs-\(UInt32.random(in: 0 ... .max))")

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func aLineRunsInTheHomeFolder() async {
        let programs = Programs()
        let output = path("folder")
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        #expect(programs.run("pwd > '\(output)'", for: "folder"))
        #expect(await wait { ends.count == 1 })
        #expect(ends.first?.0 == "folder")
        #expect(ends.first?.1 == nil)
        let printed = (try? String(contentsOfFile: output, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Nix builds with a home that is a link.
        let folder = printed.map { URL(filePath: $0).resolvingSymlinksInPath().path }
        #expect(folder == URL.homeDirectory.resolvingSymlinksInPath().path)
    }

    @Test func aProgramThatWorksHasNoFailure() async {
        let programs = Programs()
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        #expect(programs.run("exit 0", for: "ok"))
        #expect(await wait { ends.count == 1 })
        #expect(ends.first?.0 == "ok")
        #expect(ends.first?.1 == nil)
        #expect(programs.failures.isEmpty)
    }

    @Test func aProgramThatExitsWithThreeFails() async {
        let programs = Programs()
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        #expect(programs.run("exit 3", for: "three"))
        #expect(await wait { ends.count == 1 })
        #expect(ends.first?.0 == "three")
        #expect(ends.first?.1 == "ended with status 3")
        #expect(programs.failures["three"] == "ended with status 3")
        // A new start of the same name removes the old failure at once.
        #expect(programs.run("exit 0", for: "three"))
        #expect(programs.failures["three"] == nil)
        #expect(await wait { ends.count == 2 })
        #expect(ends.last?.1 == nil)
    }

    @Test func aCommandThatIsNotFoundFailsWithItsOwnText() async {
        let programs = Programs()
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        #expect(programs.run("cajon-no-such-command 2>/dev/null", for: "missing"))
        #expect(await wait { ends.count == 1 })
        let text = "ended with status 127, because a command was not found"
        #expect(ends.first?.1 == text)
        #expect(programs.failures["missing"] == text)
        programs.forgetFailures()
        #expect(programs.failures.isEmpty)
    }

    /// A program can end before its source exists, and its end is still reported once.
    @Test func aProgramThatEndsAtOnceIsStillNoticed() async {
        let programs = Programs()
        var ends: [String] = []
        programs.onEnd = { name, _ in ends.append(name) }
        for index in 0..<10 { #expect(programs.run("true", for: "quick-\(index)")) }
        #expect(await wait { ends.count == 10 })
        #expect(Set(ends) == Set((0..<10).map { "quick-\($0)" }))
        #expect(programs.failures.isEmpty)
        // Another program gives a late second report time to show itself.
        #expect(programs.run("true", for: "last"))
        #expect(await wait { ends.count == 11 })
        #expect(ends.filter { $0.hasPrefix("quick-") }.count == 10)
    }

    @Test func aFileWithoutTheExecutableBitIsNotExecutable() throws {
        let file = directory.appending(path: "plain")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let programs = Programs()
        var ended = false
        programs.onEnd = { _, _ in ended = true }
        programs.startInit(file)
        #expect(programs.failures[Programs.initName] == "is not executable")
        #expect(!ended)
    }

    /// macOS returns ENOEXEC for a text file with no #! line, and does not run it in a shell.
    @Test func aFileWithoutAFirstLineIsNotStarted() throws {
        let file = try script("noshebang", "echo hello")
        let programs = Programs()
        var ended = false
        programs.onEnd = { _, _ in ended = true }
        programs.startInit(file)
        #expect(programs.failures[Programs.initName] == "has no first line such as #!/bin/sh")
        #expect(!ended)
    }

    @Test func aStoppedInitHasNoSayAndEndsAtOnceOnAQuit() async throws {
        let programs = Programs()
        let output = path("pid")
        programs.startInit(
            try script("init", "#!/bin/sh", "trap '' TERM", "echo $$ > '\(output)'", "sleep 60"))
        #expect(await wait { number("pid") != nil })
        let pid = try #require(number("pid"))
        #expect(!programs.isFromStoppedInit(pid))
        programs.stopInit()
        #expect(programs.isFromStoppedInit(pid))
        programs.killInit()
        // Long before the 2 seconds are over.
        #expect(await wait(until: { !programs.isFromInit(pid) }, seconds: 1))
        #expect(!programs.isFromInit(0))
    }

    @Test func aFirstLineWithAMissingProgramIsAFailure() throws {
        let programs = Programs()
        programs.startInit(try script("init", "#!/nowhere/python"))
        #expect(
            programs.failures["init"] == "names a program in its first line that does not exist")
    }

    @Test func aMissingInitFileOnlyStopsTheOldOne() async throws {
        let first = try script(
            "first", "#!/bin/sh", "echo $$ > '\(path("init.pid"))'", "exec sleep 30")
        let programs = Programs()
        var ends: [String] = []
        programs.onEnd = { name, _ in ends.append(name) }
        programs.startInit(first)
        #expect(await wait { number("init.pid") != nil })
        let pid = number("init.pid") ?? 0
        #expect(pid > 0)
        #expect(programs.isFromInit(pid))
        programs.startInit(directory.appending(path: "missing"))
        #expect(programs.failures[Programs.initName] == nil)
        // The old one stops, and cajon reports no end because it stopped it itself.
        #expect(await wait { pid > 0 && !exists(pid) })
        #expect(ends.isEmpty)
        #expect(programs.failures.isEmpty)
    }

    @Test func stopInitEndsABackgroundJobOfAnInitThatEnded() async throws {
        let file = try script(
            "init", "#!/bin/sh", "echo $$ > '\(path("init.pid"))'", "sleep 30 &",
            "echo $! > '\(path("job.pid"))'", "exit 0")
        let programs = Programs()
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        programs.startInit(file)
        // The shell ends by itself and reports that it worked.
        #expect(await wait { ends.count == 1 })
        #expect(ends.first?.0 == Programs.initName)
        #expect(ends.first?.1 == nil)
        #expect(programs.failures.isEmpty)
        // The background job is in the group of init, and it still runs.
        #expect(await wait { number("job.pid") != nil })
        let shell = number("init.pid") ?? 0
        let job = number("job.pid") ?? 0
        #expect(shell > 0 && job > 0)
        #expect(programs.isFromInit(job))
        #expect(exists(job))
        programs.stopInit()
        // SIGTERM reaches the job, then SIGKILL after 2 seconds, and cajon reaps the shell.
        #expect(await wait { !exists(job) && !exists(shell) })
        #expect(ends.count == 1)
        #expect(programs.failures.isEmpty)
    }

    @Test func aNewInitReplacesTheOldOneWithoutAFailure() async throws {
        let first = try script(
            "first", "#!/bin/sh", "echo $$ > '\(path("first.pid"))'", "exec sleep 30")
        let second = try script(
            "second", "#!/bin/sh", "echo $$ > '\(path("second.pid"))'", "exec sleep 30")
        let programs = Programs()
        defer { programs.stopInit() }
        var ends: [String] = []
        programs.onEnd = { name, _ in ends.append(name) }
        programs.startInit(first)
        #expect(await wait { number("first.pid") != nil })
        let old = number("first.pid") ?? 0
        programs.startInit(second)
        #expect(programs.failures[Programs.initName] == nil)
        // The new one starts at once, while the old one waits for its SIGKILL.
        #expect(await wait { number("second.pid") != nil })
        let new = number("second.pid") ?? 0
        #expect(new > 0 && new != old)
        #expect(exists(new))
        #expect(programs.isFromInit(new))
        // After 2 seconds the old one is gone, and cajon reported neither end.
        #expect(await wait { old > 0 && !exists(old) })
        #expect(ends.isEmpty)
        #expect(programs.failures.isEmpty)
        #expect(exists(new))
        programs.stopInit()
        #expect(await wait { new > 0 && !exists(new) })
        #expect(ends.isEmpty)
    }

    @Test func onlyProcessesOfInitBelongToInit() async throws {
        let file = try script(
            "init", "#!/bin/sh", "echo $$ > '\(path("init.pid"))'", "sleep 30 &",
            "echo $! > '\(path("child.pid"))'", "wait")
        let programs = Programs()
        defer { programs.stopInit() }
        programs.startInit(file)
        #expect(await wait { number("child.pid") != nil })
        let shell = number("init.pid") ?? 0
        let child = number("child.pid") ?? 0
        #expect(shell > 0 && child > 0)
        #expect(getpgid(child) == shell)
        #expect(programs.isFromInit(child))
        #expect(!programs.isFromInit(getpid()))
        #expect(!programs.isFromInit(1))
        programs.stopInit()
        #expect(await wait { !exists(child) && !exists(shell) })
    }

    @Test func stopInitKillsAProgramThatIgnoresSIGTERM() async throws {
        let file = try script(
            "stubborn", "#!/bin/sh", "trap '' TERM", "echo $$ > '\(path("stubborn.pid"))'",
            "sleep 30 &", "echo $! > '\(path("job.pid"))'", "wait")
        let programs = Programs()
        defer { programs.stopInit() }
        var ends: [String] = []
        programs.onEnd = { name, _ in ends.append(name) }
        programs.startInit(file)
        #expect(await wait { number("stubborn.pid") != nil && number("job.pid") != nil })
        let stubborn = number("stubborn.pid") ?? 0
        let job = number("job.pid") ?? 0
        #expect(stubborn > 0 && job > 0)
        programs.stopInit()
        // SIGTERM is ignored, so only the SIGKILL after 2 seconds ends them.
        #expect(exists(stubborn))
        #expect(await wait { !exists(stubborn) && !exists(job) })
        #expect(ends.isEmpty)
        #expect(programs.failures.isEmpty)
    }

    /// cajon ignores SIGTERM, and a child of it must not inherit that.
    @Test func aChildEndsBySIGTERMEvenWhenItsParentIgnoresIt() async {
        let previous = signal(SIGTERM, SIG_IGN)
        defer {
            // The old action goes back, and restoring it cannot fail for SIGTERM.
            _ = signal(SIGTERM, previous)
        }
        let programs = Programs()
        let output = path("child.pid")
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        #expect(programs.run("echo $$ > '\(output)'; exec sleep 30", for: "child"))
        #expect(await wait { number("child.pid") != nil })
        let child = number("child.pid") ?? 0
        #expect(child > 0)
        #expect(exists(child))
        #expect(kill(child, SIGTERM) == 0)
        #expect(await wait { ends.count == 1 })
        #expect(ends.first?.1 == "was stopped by signal 15")
        #expect(programs.failures["child"] == "was stopped by signal 15")
        #expect(!exists(child))
    }

    @Test func severalProgramsOfTheSameNameRunAtOnce() async {
        let programs = Programs()
        let gate = path("gate")
        var ends: [(String, String?)] = []
        programs.onEnd = { ends.append(($0, $1)) }
        let line = "while [ ! -f '\(gate)' ]; do sleep 0.01; done; exit 3"
        #expect(programs.run(line, for: "same"))
        #expect(programs.run(line, for: "same"))
        // Both wait for the gate, so neither has ended yet.
        #expect(ends.isEmpty)
        #expect(programs.failures.isEmpty)
        #expect(FileManager.default.createFile(atPath: gate, contents: nil))
        #expect(await wait { ends.count == 2 })
        #expect(ends.map(\.0) == ["same", "same"])
        #expect(ends.allSatisfy { $0.1 == "ended with status 3" })
        #expect(programs.failures["same"] == "ended with status 3")
    }

    /// Writes an executable script in the folder of this test, one line per argument.
    private func script(_ name: String, _ lines: String...) throws -> URL {
        let file = directory.appending(path: name)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    private func path(_ name: String) -> String {
        directory.appending(path: name).path(percentEncoded: false)
    }

    /// Reads the number that a program wrote, or nil until the whole number is there.
    private func number(_ name: String) -> pid_t? {
        // The file may not exist yet, or may be empty for a moment while echo writes it.
        guard
            let text = try? String(
                contentsOf: directory.appending(path: name), encoding: .utf8)
        else { return nil }
        return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Whether a process exists, including a zombie that cajon has not reaped.
    private func exists(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0
    }

    /// Waits until a condition holds, and gives the main queue time to run the sources.
    private func wait(until condition: () -> Bool, seconds: Double = 6) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            // The test is not cancelled, so the sleep cannot fail.
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}

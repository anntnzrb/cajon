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

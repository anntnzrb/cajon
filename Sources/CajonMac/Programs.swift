import Dispatch
import Foundation
import MacPrivate

/// Starts the programs of the person, never waits for them, and knows when one fails.
final class Programs {
    /// The name of the program that runs the init file.
    static let initName = "init"

    /// Called when a program ends by itself. `failure` is nil when it worked.
    var onEnd: (_ name: String, _ failure: String?) -> Void = { _, _ in }

    /// The last failure of each program, by name, such as "ended with status 1".
    private(set) var failures: [String: String] = [:]

    /// The programs of shortcuts that are running, by number.
    private var running: [pid_t: Running] = [:]

    /// Starts a line in `/bin/sh -c`, for the shortcut with this name. Returns false when it did
    /// not start.
    @discardableResult
    func run(_ line: String, for name: String) -> Bool {
        failures[name] = nil
        let (pid, error) = Self.spawn("/bin/sh", option: "-c", line: line)
        guard error == 0 else {
            failures[name] = Self.startFailure(error)
            return false
        }
        let source = DispatchSource.makeProcessSource(
            identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.check(pid) }
        }
        running[pid] = Running(name: name, source: source)
        source.activate()
        // A program can end before its source exists, so check once now.
        check(pid)
        return true
    }

    /// Removes every failure.
    func forgetFailures() {
        failures.removeAll()
    }

    /// One program of a shortcut that is running.
    private struct Running {
        let name: String
        let source: any DispatchSourceProcess
    }

    /// One run of init. Its shell and its background jobs share its process group.
    /// Reaps a program of a shortcut if it ended, and reports its end once.
    private func check(_ pid: pid_t) {
        guard let program = running[pid] else { return }
        while true {
            var status: Int32 = 0
            // The status is a local for waitpid to fill.
            let reaped = unsafe waitpid(pid, &status, WNOHANG)
            if reaped == pid {
                running[pid] = nil
                program.source.cancel()
                let failure = Self.failure(status: status)
                if let failure { failures[program.name] = failure }
                onEnd(program.name, failure)
                return
            }
            if reaped == 0 { return }  // It still runs, so its source calls again later.
            if errno == EINTR { continue }
            // ECHILD means that another check already reaped it and reported its end.
            running[pid] = nil
            program.source.cancel()
            return
        }
    }

    /// Reads the status of a run of init without reaping it, and reports its end once.
    private static func spawn(_ program: String, option: String? = nil, line: String? = nil)
        -> (pid: pid_t, error: Int32)
    {
        var pid: pid_t = 0
        let home = URL.homeDirectory.path(percentEncoded: false)
        let error = unsafe cajon_spawn(program, option, line, home, &pid)
        return (pid, error)
    }

    /// Sends a signal to the process group of init.
    private static func startFailure(_ code: Int32) -> String {
        switch code {
        case EACCES: "is not executable"
        // The file itself exists, so this is about the program in its first line.
        case ENOENT: "names a program in its first line that does not exist"
        case ENOEXEC: "has no first line such as #!/bin/sh"
        default: "did not start: \(unsafe String(cString: strerror(code)))"
        }
    }

    /// The failure of a program that waitpid reported, or nil when it worked.
    private static func failure(status: Int32) -> String? {
        // The low 7 bits are zero when the program exited, and the signal that stopped it
        // otherwise.
        let signal = status & 0x7f
        guard signal == 0 else { return "was stopped by signal \(signal)" }
        return failure(exit: (status >> 8) & 0xff)
    }

    /// The failure of a program that ended with this exit status, or nil when it worked.
    private static func failure(exit code: Int32) -> String? {
        switch code {
        case 0: nil
        case 127: "ended with status 127, because a command was not found"
        default: "ended with status \(code)"
        }
    }

    /// The failure of init, from the code and the status that waitid reported.
}

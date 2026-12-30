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
    /// The runs of init that cajon still tracks, by the number of their shell.
    private var inits: [pid_t: Init] = [:]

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
            MainActor.assumeIsolated { self?.check(pid, isEnding: true) }
        }
        running[pid] = Running(name: name, source: source)
        source.activate()
        // A program can end before its source exists, so check once now.
        check(pid)
        return true
    }

    /// Starts the file as init, after it stops the one from before.
    ///
    /// A missing file only stops the one from before, and is not a failure.
    func startInit(_ file: URL) {
        stopInit()
        failures[Self.initName] = nil
        let path = file.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return }
        let (pid, error) = Self.spawn(path)
        guard error == 0 else {
            failures[Self.initName] = Self.startFailure(error)
            return
        }
        let process = Init(pid: pid)
        let source = DispatchSource.makeProcessSource(
            identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.checkInit(pid, isEnding: true) }
        }
        process.source = source
        inits[pid] = process
        source.activate()
        // The shell can end before its source exists, so check once now.
        checkInit(pid)
    }

    /// Stops every run of init and the background jobs of each one.
    ///
    /// It sends SIGTERM to each group, and after 2 seconds SIGKILL. It reaps a shell only after
    /// the SIGKILL, once it ended.
    func stopInit() {
        for process in Array(inits.values) where !process.stopped {
            process.stopped = true
            Self.signalGroup(process.pid, SIGTERM)
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + .seconds(2))
            timer.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.killInit(process.pid) }
            }
            process.timer = timer
            timer.activate()
        }
    }

    /// Ends at once what `stopInit` asked to end.
    func killInit() {
        for process in inits.values where process.stopped { Self.signalGroup(process.pid, SIGKILL) }
    }

    /// Whether a process belongs to init: its group number is the number of an init shell.
    func isFromInit(_ process: pid_t) -> Bool { run(of: process) != nil }

    /// Whether a process belongs to an init that has to end, so nothing that it asks counts.
    func isFromStoppedInit(_ process: pid_t) -> Bool { run(of: process)?.stopped == true }

    private func run(of process: pid_t) -> Init? {
        // 0 means this process to getpgid. It returns -1 when there is no such process.
        process > 0 ? inits[getpgid(process)] : nil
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
    private final class Init {
        let pid: pid_t
        var source: (any DispatchSourceProcess)?
        /// The timer that sends SIGKILL when SIGTERM was not enough.
        var timer: (any DispatchSourceTimer)?
        /// Whether the shell has ended. Its zombie stays until stopInit reaps it.
        var ended = false
        /// Whether cajon asked this run to stop, so its end is no failure and goes unreported.
        var stopped = false
        /// Whether SIGKILL has gone to the group. cajon reaps the shell only after it has.
        var killed = false

        init(pid: pid_t) {
            self.pid = pid
        }
    }

    /// Checks again soon. macOS sometimes reports the end of a program a moment before waitpid can
    /// see it, and reports it only once.
    private func soon(_ check: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) {
            MainActor.assumeIsolated(check)
        }
    }

    /// Reaps a program of a shortcut if it ended, and reports its end once.
    ///
    /// `isEnding` means that macOS already reported the end.
    private func check(_ pid: pid_t, isEnding: Bool = false) {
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
            if reaped == 0 {
                // While it still runs, its source calls later.
                if isEnding { soon { [weak self] in self?.check(pid, isEnding: true) } }
                return
            }
            if errno == EINTR { continue }
            // ECHILD means that another check already reaped it and reported its end.
            running[pid] = nil
            program.source.cancel()
            return
        }
    }

    /// Reads the status of a run of init without reaping it, and reports its end once.
    ///
    /// `isEnding` means that macOS already reported the end.
    private func checkInit(_ pid: pid_t, isEnding: Bool = false) {
        guard let process = inits[pid] else { return }
        if process.ended {
            reapInit(process)
            return
        }
        while true {
            // waitid fills this with the number, the code, and the status of the shell.
            var info = unsafe siginfo_t()
            let result = unsafe waitid(P_PID, UInt32(pid), &info, WEXITED | WNOHANG | WNOWAIT)
            if result == -1 {
                if errno == EINTR { continue }
                // ECHILD means that the shell was already reaped, so its end was reported.
                // With these arguments no other error can happen.
                return
            }
            // si_pid is zero while the shell has not changed state.
            guard unsafe info.si_pid == pid else {
                if isEnding { soon { [weak self] in self?.checkInit(pid, isEnding: true) } }
                return
            }
            process.ended = true
            process.source?.cancel()
            process.source = nil
            if process.stopped {
                reapInit(process)
                return
            }
            let failure = unsafe Self.failure(code: info.si_code, status: info.si_status)
            if let failure { failures[Self.initName] = failure }
            onEnd(Self.initName, failure)
            return
        }
    }

    /// Reaps the shell of init once cajon stopped it and sent SIGKILL to its group.
    private func reapInit(_ process: Init) {
        guard process.ended, process.killed, inits[process.pid] === process else { return }
        while true {
            var status: Int32 = 0
            let result = unsafe waitpid(process.pid, &status, 0)
            if result == -1 && errno == EINTR { continue }
            // The shell is a zombie already, so this does not wait. The status is not used:
            // cajon stopped this run, so it is not a failure. ECHILD means that it was reaped
            // before.
            inits[process.pid] = nil
            process.timer?.cancel()
            process.timer = nil
            return
        }
    }

    /// Sends SIGKILL to the group of init after the grace period, and reaps what is left.
    private func killInit(_ pid: pid_t) {
        guard let process = inits[pid], !process.killed else { return }
        process.killed = true
        process.timer?.cancel()
        process.timer = nil
        Self.signalGroup(pid, SIGKILL)
        checkInit(pid)
    }

    /// Starts a program in the home folder, in its own process group.
    private static func spawn(_ program: String, option: String? = nil, line: String? = nil)
        -> (pid: pid_t, error: Int32)
    {
        var pid: pid_t = 0
        let home = URL.homeDirectory.path(percentEncoded: false)
        let error = unsafe cajon_spawn(program, option, line, home, &pid)
        return (pid, error)
    }

    /// Sends a signal to the process group of init.
    private static func signalGroup(_ pid: pid_t, _ signal: Int32) {
        // ESRCH only means that the group has no process left to signal.
        _ = kill(-pid, signal)
    }

    /// What to tell the person when a program did not start.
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
    private static func failure(code: Int32, status: Int32) -> String? {
        switch code {
        case CLD_EXITED: failure(exit: status)
        default:
            // CLD_KILLED, or CLD_DUMPED when it also wrote a core file.
            "was stopped by signal \(status)"
        }
    }
}

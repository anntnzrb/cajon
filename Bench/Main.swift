// Measures a window manager from outside: from the start of its command until the window server
// shows every window in place. The same code measures every manager.
//
// usage: bench <cajon|aerospace> [--windows 20] [--switches 200]
//
// It opens windows of its own and switches workspaces for a while, so do not use the Mac
// meanwhile. The manager must be running.

import AppKit
import CajonCore

/// How to talk to one manager.
struct Subject {
    let program: String
    let process: String
    let version: [String]
    let current: [String]
    let workspace: (String) -> [String]
    let send: (UInt32, String) -> [String]

    static func named(_ name: String) -> Subject? {
        switch name {
        case "cajon":
            Subject(
                program: "cajon", process: "cajon", version: ["--version"],
                current: ["state", "--json"],
                workspace: { ["workspace", $0] }, send: { ["send", $1, "--window", "\($0)"] })
        case "aerospace":
            Subject(
                program: "aerospace", process: "AeroSpace", version: ["--version"],
                current: ["list-workspaces", "--focused"], workspace: { ["workspace", $0] },
                send: { ["move-node-to-workspace", "--window-id", "\($0)", $1] })
        default: nil
        }
    }

    /// The active workspace, read from either kind of output.
    func active() throws -> String {
        let output = try run(program, current)
        let state =
            try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        return state?["active"] as? String ?? output.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// Runs a program and returns its output.
@discardableResult
func run(_ program: String, _ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = [program] + arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw Failure(description: "\(program) \(arguments.joined(separator: " ")) failed")
    }
    return String(decoding: output, as: UTF8.self)
}

/// The windows of one process, as the window server shows them.
func frames(of pid: pid_t) -> [UInt32: Frame] {
    let list =
        CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
        as? [[CFString: Any]]
    return (list ?? []).reduce(into: [:]) { frames, window in
        guard window[kCGWindowOwnerPID] as? pid_t == pid,
            window[kCGWindowLayer] as? Int == 0, let id = window[kCGWindowNumber] as? UInt32,
            let bounds = window[kCGWindowBounds] as? NSDictionary,
            let rect = CGRect(dictionaryRepresentation: bounds), rect.height > 100
        else { return }
        frames[id] = Frame(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}

func displays() -> [Frame] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    // The capacity matches the buffer.
    _ = unsafe CGGetActiveDisplayList(UInt32(ids.count), &ids, &count)
    return ids.prefix(Int(count)).map {
        let rect = CGDisplayBounds($0)
        return Frame(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}

/// Waits until a condition holds, checking every half a millisecond.
func wait(seconds: Double, for reason: String, _ condition: () -> Bool) throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while !condition() {
        guard ContinuousClock.now < end else {
            throw Failure(description: "gave up after \(seconds) s: \(reason)")
        }
        usleep(500)
    }
}

/// A second copy of this program is the app that owns the windows.
func openWindows(_ count: Int) -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let windows = (0..<count).map { index in
        let window = NSWindow(
            contentRect: NSRect(x: 60 + 14 * index, y: 120 + 10 * index, width: 420, height: 260),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "bench \(index)"
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        return window
    }
    withExtendedLifetime(windows) { app.run() }
    exit(0)
}

func median(_ values: [Double], at share: Double = 0.5) -> Double {
    let sorted = values.sorted()
    let index = min(sorted.count - 1, Int(Double(sorted.count) * share))
    return (sorted[index] * 10).rounded() / 10
}

func milliseconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
}

func measure(_ subject: Subject, windows count: Int, switches: Int) throws {
    let before = try subject.active()
    let owner = Process()
    owner.executableURL = Bundle.main.executableURL
    owner.arguments = ["windows", "\(count)"]
    try owner.run()
    defer {
        owner.terminate()
        _ = try? run(subject.program, subject.workspace(before))
    }
    let pid = owner.processIdentifier
    try wait(seconds: 10, for: "the windows did not open") { frames(of: pid).count == count }
    // The manager needs a moment to notice them.
    sleep(2)
    let ids = frames(of: pid).keys.sorted()
    let first = Set(ids.prefix(count / 2))
    for id in ids {
        try run(subject.program, subject.send(id, first.contains(id) ? "bench-a" : "bench-b"))
    }
    let screens = displays()
    let isInPlace = { (shown: Set<UInt32>) -> Bool in
        let actual = frames(of: pid)
        return ids.allSatisfy { id in
            actual[id]?.isReachable(on: screens) == shown.contains(id)
        }
    }
    try run(subject.program, subject.workspace("bench-b"))
    try wait(seconds: 5, for: "the first switch did not finish") {
        isInPlace(Set(ids).subtracting(first))
    }
    var complete: [Double] = []
    var command: [Double] = []
    let cpuBefore = try cpuTime(subject)
    for number in 0..<switches {
        let toFirst = number.isMultiple(of: 2)
        let start = ContinuousClock.now
        try run(subject.program, subject.workspace(toFirst ? "bench-a" : "bench-b"))
        command.append(milliseconds(ContinuousClock.now - start))
        try wait(seconds: 5, for: "switch \(number) did not finish") {
            isInPlace(toFirst ? first : Set(ids).subtracting(first))
        }
        complete.append(milliseconds(ContinuousClock.now - start))
        usleep(50_000)
    }
    let cpu = try cpuTime(subject) - cpuBefore
    let version = try run(subject.program, subject.version).split(separator: "\n").first ?? ""
    print("manager: \(subject.program) \(version)")
    print("windows: \(count), switches: \(switches)")
    print("until in place: median \(median(complete)) ms, p95 \(median(complete, at: 0.95)) ms")
    print("command alone: median \(median(command)) ms, p95 \(median(command, at: 0.95)) ms")
    print("processor time for 100 switches: \((cpu / Double(switches) * 1e4).rounded() / 100) s")
    print("memory: \(try memory(subject))")
}

func processID(_ subject: Subject) throws -> String {
    let output = try run("pgrep", ["-x", subject.process])
    guard let first = output.split(separator: "\n").first else {
        throw Failure(description: "\(subject.process) is not running")
    }
    return String(first)
}

/// Seconds of processor time, from the `minutes:seconds` of `ps`.
func cpuTime(_ subject: Subject) throws -> Double {
    let text = try run("ps", ["-o", "time=", "-p", try processID(subject)])
    return text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        .reduce(0) { $0 * 60 + (Double($1) ?? 0) }
}

/// The footprint, which leaves out the system code that every program shares.
func memory(_ subject: Subject) throws -> String {
    let lines = try run("footprint", ["-p", try processID(subject)]).split(separator: "\n")
    let line = lines.first { $0.contains("Footprint:") } ?? ""
    return line.split(separator: ":").last.map { $0.split(separator: "(")[0] }?
        .trimmingCharacters(in: .whitespaces) ?? "unknown"
}

@main
struct Main {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "windows", let count = arguments.last.flatMap({ Int($0) }) {
            openWindows(count)
        }
        func option(_ name: String, _ standard: Int) -> Int {
            arguments.firstIndex(of: name).flatMap { index in
                arguments.dropFirst(index + 1).first.flatMap { Int($0) }
            } ?? standard
        }
        guard let subject = arguments.first.flatMap(Subject.named) else {
            print("usage: bench <cajon|aerospace> [--windows 20] [--switches 200]")
            exit(2)
        }
        do {
            try measure(
                subject, windows: max(2, option("--windows", 20)),
                switches: max(2, option("--switches", 200)))
        } catch {
            print("bench: \(error)")
            exit(1)
        }
    }
}

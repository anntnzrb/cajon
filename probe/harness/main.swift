// lean-bench <workload> [--windows N] [--runs N] [--allocs]
// One workload per process, on windows of its own, with the files in a temporary folder.
import AppKit
import CajonCore
import CajonProtocol
import LeanCount

@testable import CajonMac

let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String, _ standard: Int) -> Int {
    arguments.firstIndex(of: name).flatMap { Int(arguments[$0 + 1]) } ?? standard
}
let workload = arguments.first ?? "idle"
let count = option("--windows", 6)
let runs = option("--runs", 200)
let journalLines = option("--journal", 0)
let countsAllocations = arguments.contains("--allocs")

let directory = URL.temporaryDirectory.appending(path: "lean-\(UUID().uuidString)")
let storage = Storage(directory: directory, configuration: directory.appending(path: "config"))
var windows: [NSWindow] = []

func pump(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

func environment() -> Manager.Environment {
    // The windows belong to several apps in real use. Here they are all of this process.
    let app = Manager.AppInfo(pid: getpid(), bundleID: "test", name: "Test")
    return Manager.Environment(
        storage: storage,
        settings: Settings(
            initialWorkspace: Settings.standard.initialWorkspace, rules: [:], shortcuts: [:]),
        applications: { [app] }, frontmost: { getpid() }, isTrusted: { AXIsProcessTrusted() || true },
        otherManager: { nil }, isLocked: System.isLocked, keyboardLayout: { nil }, leaveFocus: {})
}

func measure(_ name: String, each body: () throws -> Void, between: () -> Void = {}) rethrows {
    var walls: [Double] = []
    var cpu = 0.0, instructions = 0.0, allocations = 0.0, bytes = 0.0
    for index in -10..<runs {
        if countsAllocations { lean_malloc_start() }
        var a = LeanUsage(), b = LeanUsage()
        unsafe lean_usage(&a)
        let start = ContinuousClock.now
        try autoreleasepool { try body() }
        let wall = ContinuousClock.now - start
        unsafe lean_usage(&b)
        var n: UInt64 = 0, size: UInt64 = 0
        if countsAllocations { unsafe lean_malloc_stop(&n, &size) }
        between()
        guard index >= 0 else { continue }
        walls.append(Double(wall.components.attoseconds) / 1e15 + Double(wall.components.seconds) * 1e3)
        cpu += b.cpu_ms - a.cpu_ms
        instructions += b.instructions - a.instructions
        allocations += Double(n)
        bytes += Double(size)
    }
    walls.sort()
    var end = LeanUsage()
    unsafe lean_usage(&end)
    let n = Double(runs)
    func f(_ value: Double, _ digits: Int = 3) -> String { String(format: "%.\(digits)f", value) }
    let extra = countsAllocations ? " allocs=\(f(allocations / n, 0)) kB=\(f(bytes / n / 1024, 1))" : ""
    print(
        "\(name) windows=\(count) p50=\(f(walls[walls.count / 2])) p95=\(f(walls[walls.count * 95 / 100])) ms"
            + " cpu=\(f(cpu / n)) ms Minstr=\(f(instructions / n)) footprint=\(f(end.footprint_mb, 1)) peak=\(f(end.peak_mb, 1)) MB written=\(f(end.written_kb, 0))kB"
            + extra)
}

extension Manager {
    func run(_ line: String) throws {
        guard case .command(let command) = try Request(line) else { return }
        try perform(command, cause: "client", trigger: line)
    }
}

func fixtureJournal(_ lines: Int) throws {
    var data = Data()
    let calls = (0..<8).map {
        CallRecord(call: "minimized", window: UInt32(1000 + $0), pid: 48599, result: "ok", ms: 0.25)
    }
    for seq in 1...max(lines, 1) {
        data += try JSON.line(
            Entry(
                seq: seq, time: .now, cause: "shortcut", trigger: "option+2", result: "ok", ms: 33.3,
                active: "2", previous: "1", focused: 1000,
                displays: [.init(id: "37D8832A-2D66-02CA-B9F7-8F30A301B230", workspace: "2")],
                actions: ["park 1000", "restore 1001"], calls: calls))
    }
    try data.write(to: storage.journal)
}

func main() throws {
    try storage.prepare()
    defer { try? FileManager.default.removeItem(at: directory) }
    if journalLines > 0 { try fixtureJournal(journalLines) }
    for index in 0..<count {
        let window = NSWindow(
            contentRect: NSRect(x: 60 + 7 * index, y: 100 + 5 * index, width: 420, height: 260),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: false)
        window.title = "lean \(index)"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.orderFrontRegardless()
        windows.append(window)
    }
    pump(0.8)
    if workload == "start" {
        try measure("start") {
            let manager = Manager(environment: environment())
            manager.start()
            manager.stop()
        } between: { pump(0.02) }
        return
    }
    let manager = Manager(environment: environment())
    manager.start()
    pump(0.8)
    guard manager.state.windows.count == count else {
        fatalError("found \(manager.state.windows.count) of \(count)")
    }
    let ids = windows.map { UInt32($0.windowNumber) }
    for (index, id) in ids.enumerated() where index % 2 == 1 { try manager.run("send 2 --window \(id)") }
    pump(0.8)
    let menu = MenuBar(
        source: .init(
            content: { nil }, problems: { [] }, windows: { [] }, perform: { _ in }, reload: {},
            openSettings: {}, showSteps: {}, copyDiagnostics: {}, update: { nil }, quit: {}))
    let cover = ParkedCover()
    func updateScreen() {
        menu.show(manager.menuTitle())
        cover.show(over: manager.parkedStrips())
    }
    manager.onChange = updateScreen
    updateScreen()
    pump(0.2)
    var number = 0
    switch workload {
    case "idle":
        measure("idle") {
            manager.evaluate(lookingForOtherManager: false)
            _ = System.isLocked()
            manager.noteWindows()
            updateScreen()
        } between: { usleep(2000) }
    case "switch":
        // The command alone. The check 300 ms later runs between the measurements.
        try measure("switch") {
            number += 1
            try manager.run("workspace \(number % 2 + 1)")
        } between: { pump(0.45) }
    case "cycle":
        // A switch with everything that follows it, until nothing is left to do.
        try measure("cycle") {
            number += 1
            try manager.run("workspace \(number % 2 + 1)")
            pump(0.8)
        }
    case "trusted":
        measure("trusted") { _ = AXIsProcessTrusted() }
    case "title":
        measure("title") { menu.show(manager.menuTitle()) }
    case "strips":
        measure("strips") { cover.show(over: manager.parkedStrips()) }
    case "note":
        measure("note") { manager.noteWindows() }
    case "evaluate":
        measure("evaluate") { manager.evaluate(lookingForOtherManager: false) }
    case "other":
        measure("other") { _ = System.otherManager() }
    case "names":
        measure("names") { _ = System.processNames() }
    case "running":
        measure("running") { _ = NSWorkspace.shared.runningApplications.count }
    case "bundles":
        measure("bundles") { for app in NSWorkspace.shared.runningApplications { _ = app.bundleIdentifier } }
    case "same":
        try measure("same") { try manager.run("workspace \(manager.state.active.name)") } between: { pump(0.01) }
    case "event":
        measure("event") {
            manager.appChanged(getpid())
            pump(0.001)
        } between: { pump(0.4) }
    case "state":
        try measure("state") { _ = try JSON.line(manager.report()) }
    case "layout":
        measure("layout") { _ = System.layout() }
    case "locked":
        measure("locked") { _ = System.isLocked() }
    case "frames":
        let all = ids.map { WindowID(rawValue: $0) }
        measure("frames") { _ = System.windowFrames(of: all) }
    case "secure":
        measure("secure") { _ = System.secureInputHolder() }
    case "events":
        measure("events") { _ = manager.journal.last(1000) }
    case "append":
        let entry = manager.journal.last(1)[0]
        measure("append") { manager.journal.append(entry) }
    case "save":
        let saved = storage.load()!
        try measure("save") { try storage.save(saved) }
    default: fatalError("unknown workload")
    }
    manager.stop()
}

let app = NSApplication.shared
app.setActivationPolicy(arguments.contains("--accessory") ? .accessory : .prohibited)
Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in
    MainActor.assumeIsolated {
        do { try main() } catch { fatalError("\(error)") }
        exit(0)
    }
}
app.run()
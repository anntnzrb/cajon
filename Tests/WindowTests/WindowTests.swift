// Real windows of this process, which macOS lets it control without a permission.
//
// This is a program and not a test target, because AppKit ends the event loop of Swift Testing,
// which then reports success. It needs a desktop session: `swift run window-tests`.

// The tests reach into the manager, which only a debug build allows. A release build of the
// package still compiles this file.
#if DEBUG
    import AppKit
    import Carbon
    import CajonCore
    import CajonProtocol

    @testable import CajonMac

    final class WindowTests {
        private let directory = URL.temporaryDirectory.appending(path: "cajon-\(UUID().uuidString)")
        private var windows: [NSWindow] = []

        init() throws {
            try storage.prepare()
            for number in 0..<3 {
                windows.append(
                    makeWindow(x: 120 + 90 * Double(number), y: 160 + 40 * Double(number)))
            }
        }

        isolated deinit {
            for window in windows { window.close() }
            try? FileManager.default.removeItem(at: directory)
        }

        private var storage: Storage { Storage(directory: directory) }

        func aHundredSwitchesLeaveEveryWindowInPlace() async throws {
            let manager = try await startedManager()
            let before = frames()
            try manager.run("send 2 --window \(id(0))")
            try manager.run("send web --window \(id(1))")
            for _ in 0..<25 {
                for name in ["2", "web", "empty", "1"] { try manager.run("workspace \(name)") }
            }
            try await settle()
            expect(!isReachable(0))
            expect(!isReachable(1))
            expect(frames()[2] == before[2])
            manager.stop()
            try await settle()
            expect(frames() == before)
        }

        func switchingShowsOnlyTheActiveWorkspace() async throws {
            let manager = try await startedManager()
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            expect([isReachable(0), isReachable(1), isReachable(2)] == [false, true, true])
            try manager.run("workspace 2")
            try await settle()
            expect([isReachable(0), isReachable(1), isReachable(2)] == [true, false, false])
            expect(manager.state.focused?.rawValue == id(0))
            expect(manager.diagnose().problems.map(\.code).contains("windows_misplaced") == false)
            manager.stop()
        }

        func aKilledManagerLosesNoWindow() async throws {
            let before: [CGRect]
            do {
                let killed = try await startedManager()
                before = frames()
                try killed.run("send 2 --window \(id(0))")
                try killed.run("send web --window \(id(1))")
                try await settle()
                expect(!isReachable(0))
                // It is released here without a chance to restore anything.
            }
            let next = try await startedManager()
            expect(next.lastCrash != nil)
            expect(next.state.windows[WindowID(rawValue: id(1))]?.workspace.name == "web")
            next.stop()
            try await settle()
            expect(frames() == before)
        }

        func aStrandedWindowWithoutARecordComesBack() async throws {
            guard let screen = NSScreen.main?.frame else { throw Failure("no display") }
            windows[0].setFrameOrigin(NSPoint(x: screen.maxX - 1, y: screen.minY + 1 - 200))
            try await settle()
            expect(!isReachable(0))
            let manager = try await startedManager()
            expect(isReachable(0))
            manager.stop()
        }

        func aFrameSetByAnotherToolIsKept() async throws {
            let manager = try await startedManager()
            windows[0].setFrame(NSRect(x: 260, y: 240, width: 380, height: 260), display: true)
            try await settle()
            let moved = frames()
            try manager.run("workspace 2")
            try manager.run("workspace previous")
            try await settle()
            expect(frames() == moved)
            manager.stop()
        }

        func openedAndClosedWindowsAreNoticed() async throws {
            let manager = try await startedManager()
            windows.append(makeWindow(x: 400, y: 300))
            try await settle()
            let opened = WindowID(rawValue: id(3))
            expect(manager.state.windows[opened] != nil)
            windows.removeLast().close()
            try await settle()
            expect(manager.state.windows[opened] == nil)
            manager.stop()
        }

        func anotherTabStaysInTheWorkspaceOfItsWindow() async throws {
            let manager = try await startedManager()
            try manager.run("send web --window \(id(0))")
            try manager.run("workspace web")
            try await settle()
            let tab = makeWindow(x: 0, y: 0)
            windows.append(tab)
            for window in [windows[0], tab] { window.tabbingMode = .preferred }
            windows[0].addTabbedWindow(tab, ordered: .above)
            tab.orderFrontRegardless()
            try await settle()
            // The first tab is behind now, and the window goes to another workspace.
            expect(manager.state.windows[WindowID(rawValue: id(3))]?.workspace.name == "web")
            try manager.run("send 5 --window \(id(3))")
            try manager.run("workspace 5")
            try await settle()
            windows[0].orderFrontRegardless()
            windows[0].tabGroup?.selectedWindow = windows[0]
            try await settle()
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "5")
            expect(isReachable(0))
            manager.stop()
        }

        func aRuleDoesNotSwitchTheWorkspaceWhenTheNewWindowTakesTheKeyboard() async throws {
            let two = Workspace("2")
            let manager = try await startedManager(
                environment(rules: two.map { ["test": $0] } ?? [:], frontmost: { getpid() }))
            for index in 0..<3 { try manager.run("send 1 --window \(id(index))") }
            try manager.run("workspace 1")
            try await settle()
            windows.append(makeWindow(x: 300, y: 300))
            windows[3].makeKeyAndOrderFront(nil)
            try await settle(seconds: 1.2)
            expect(manager.state.active.name == "1", manager.state.active.name)
            expect(manager.state.windows[WindowID(rawValue: id(3))]?.workspace == two)
            expect(!isReachable(3))
            // Later, the same report means that a person chose the window.
            try await settle(seconds: 1.5)
            windows[0].makeKeyAndOrderFront(nil)
            try await settle()
            windows[3].makeKeyAndOrderFront(nil)
            try await settle(seconds: 1.2)
            expect(manager.state.active == two, manager.state.active.name)
            manager.stop()
        }

        func aShortcutRunsItsCommand() async throws {
            var pressed: [Command] = []
            let table = ShortcutTable.standard
            let listener = ShortcutListener(table: table) { _, command in pressed.append(command) }
            expect(listener.failed.isEmpty, "\(listener.failed.map(\.name))")
            // Carbon receives the same event that a key press causes.
            var event: EventRef?
            var key = EventHotKeyID(signature: 0x636A_6F6E, id: UInt32(table.count - 1))
            // The pointers are used only during each call, and the size matches the value.
            _ = unsafe CreateEvent(
                nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
            _ = unsafe SetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                MemoryLayout<EventHotKeyID>.size, &key)
            _ = unsafe SendEventToEventTarget(event, GetApplicationEventTarget())
            unsafe ReleaseEvent(event)
            expect(pressed == [.previous], "\(pressed)")
        }

        func aNormalQuitIsNotACrash() async throws {
            for _ in 0..<4 {
                let waiting = Manager(environment: environment(otherManager: { "AeroSpace" }))
                waiting.start()
                waiting.stop()
                let manager = try await startedManager()
                expect(manager.lastCrash == nil)
                manager.stop()
            }
        }

        func aMinimizedWindowIsLeftAlone() async throws {
            let manager = try await startedManager()
            let window = WindowID(rawValue: id(0))
            windows[0].miniaturize(nil)
            try await settle(seconds: 1.5)
            expect(manager.state.windows[window]?.isSetAside == true)
            windows[0].deminiaturize(nil)
            try await settle(seconds: 1.5)
            expect(manager.state.windows[window]?.isSetAside == false)
            manager.stop()
        }

        func repeatedCrashesReturnEveryWindowAndStop() async throws {
            let before = frames()
            for _ in 0..<3 {
                let killed = try await startedManager()
                try killed.run("send 2 --window \(id(0))")
            }
            let last = Manager(environment: environment())
            last.start()
            try await settle()
            expect(last.standby == .repeatedCrashes)
            expect(frames() == before)
        }

        func anotherManagerMakesItWaitWithEveryWindowBack() async throws {
            let before = frames()
            var other: String?
            let manager = Manager(environment: environment(otherManager: { other }))
            manager.start()
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            other = "AeroSpace"
            manager.evaluate()
            try await settle()
            expect(manager.standby == .otherManager("AeroSpace"))
            expect(frames() == before)
            other = nil
            manager.evaluate()
            expect(manager.standby == nil)
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "2")
            manager.stop()
        }

        // MARK: - Helpers

        private func makeWindow(x: Double, y: Double) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: x, y: y, width: 300, height: 180),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
                defer: false)
            window.title = "Cajón test"
            window.isReleasedWhenClosed = false
            // The settings of the user can turn separate windows into tabs.
            window.tabbingMode = .disallowed
            window.orderFrontRegardless()
            return window
        }

        private func startedManager(_ custom: Manager.Environment? = nil) async throws -> Manager {
            let manager = Manager(environment: custom ?? environment())
            try await settle()
            manager.start()
            try await settle()
            guard manager.state.windows.count == windows.count else {
                throw Failure("found \(manager.state.windows.count) of \(windows.count) windows")
            }
            return manager
        }

        private func environment(
            rules: [String: Workspace] = [:], frontmost: @escaping () -> pid_t? = { nil },
            otherManager: @escaping () -> String? = { nil }
        ) -> Manager.Environment {
            let app = Manager.AppInfo(pid: getpid(), bundleID: "test", name: "Test")
            return Manager.Environment(
                storage: storage,
                settings: Settings(
                    initialWorkspace: Settings.standard.initialWorkspace, rules: rules),
                shortcuts: [], applications: { [app] }, frontmost: frontmost,
                isTrusted: { true }, otherManager: otherManager, leaveFocus: {})
        }

        private func id(_ index: Int) -> UInt32 { UInt32(windows[index].windowNumber) }

        private func frames() -> [CGRect] { windows.map(\.frame) }

        /// Asks the window server, not the window, where the window is.
        private func isReachable(_ index: Int) -> Bool {
            System.windowFrames()[WindowID(rawValue: id(index))]?
                .isReachable(on: System.displays()) ?? false
        }

        private func settle(seconds: Double = 0.8) async throws {
            try await Task.sleep(for: .seconds(seconds))
        }
    }

    extension Manager {
        /// Runs a command written as a client writes it.
        fileprivate func run(_ line: String) throws {
            guard case .command(let command) = try Request(line) else { return }
            try perform(command, cause: "client", trigger: line)
        }
    }

    struct Failure: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    private var failures = 0

    private func expect(
        _ condition: Bool, _ note: String = "", line: Int = #line
    ) {
        guard !condition else { return }
        failures += 1
        print("  failed at line \(line) \(note)")
    }

    extension WindowTests {
        static let all: [(String, (WindowTests) -> () async throws -> Void)] = [
            (
                "aHundredSwitchesLeaveEveryWindowInPlace",
                WindowTests.aHundredSwitchesLeaveEveryWindowInPlace
            ),
            (
                "switchingShowsOnlyTheActiveWorkspace",
                WindowTests.switchingShowsOnlyTheActiveWorkspace
            ),
            ("aKilledManagerLosesNoWindow", WindowTests.aKilledManagerLosesNoWindow),
            (
                "aStrandedWindowWithoutARecordComesBack",
                WindowTests.aStrandedWindowWithoutARecordComesBack
            ),
            ("aFrameSetByAnotherToolIsKept", WindowTests.aFrameSetByAnotherToolIsKept),
            ("openedAndClosedWindowsAreNoticed", WindowTests.openedAndClosedWindowsAreNoticed),
            (
                "anotherTabStaysInTheWorkspaceOfItsWindow",
                WindowTests.anotherTabStaysInTheWorkspaceOfItsWindow
            ),
            (
                "aRuleDoesNotSwitchTheWorkspaceWhenTheNewWindowTakesTheKeyboard",
                WindowTests.aRuleDoesNotSwitchTheWorkspaceWhenTheNewWindowTakesTheKeyboard
            ),
            ("aShortcutRunsItsCommand", WindowTests.aShortcutRunsItsCommand),
            ("aNormalQuitIsNotACrash", WindowTests.aNormalQuitIsNotACrash),
            ("aMinimizedWindowIsLeftAlone", WindowTests.aMinimizedWindowIsLeftAlone),
            (
                "repeatedCrashesReturnEveryWindowAndStop",
                WindowTests.repeatedCrashesReturnEveryWindowAndStop
            ),
            (
                "anotherManagerMakesItWaitWithEveryWindowBack",
                WindowTests.anotherManagerMakesItWaitWithEveryWindowBack
            ),
        ]
    }

    @main
    struct Main {
        static func main() {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let filter = CommandLine.arguments.dropFirst().first ?? ""
            Task {
                let tests = WindowTests.all.filter { filter.isEmpty || $0.0.contains(filter) }
                for (name, test) in tests {
                    let before = failures
                    do {
                        try await test(try WindowTests())()
                    } catch {
                        expect(false, "threw \(error)")
                    }
                    print(failures == before ? "ok" : "FAILED", name)
                }
                print("\(tests.count) window tests, \(failures) failures")
                exit(tests.isEmpty || failures > 0 ? 1 : 0)
            }
            app.run()
        }
    }
#else
    @main
    struct Main {
        static func main() {
            fatalError("build the window tests for debugging")
        }
    }
#endif

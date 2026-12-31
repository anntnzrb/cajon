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

    import VirtualDisplay

    @testable import CajonMac

    final class WindowTests {
        private let directory = URL.temporaryDirectory.appending(path: "cajon-\(UUID().uuidString)")
        private var windows: [NSWindow] = []
        /// Each one is connected until it is released.
        private var displays: [CGVirtualDisplay] = []

        init() throws {
            try storage.prepare()
            for number in 0..<3 {
                windows.append(
                    makeWindow(x: 120 + 90 * Double(number), y: 160 + 40 * Double(number)))
            }
        }

        isolated deinit {
            for window in windows { window.close() }
            autoreleasepool { displays = [] }
            try? FileManager.default.removeItem(at: directory)
        }

        private var storage: Storage {
            Storage(directory: directory, configuration: directory.appending(path: "config"))
        }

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
            expect(frames() == before, "\(frames()), not \(before)")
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

        func aReplyHasTheNewFrameAtOnce() async throws {
            let manager = try await startedManager()
            let before = manager.report().windows.first { $0.id == id(0) }?.frame
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            try manager.run("send 1 --window \(id(0))")
            let after = manager.report().windows.first { $0.id == id(0) }?.frame
            expect(before != nil && after == before)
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
            expect(frames() == before, "\(frames()), not \(before)")
        }

        /// The file is the only way back after a crash, and someone can have deleted it.
        func aPlaceIsSavedAgainBeforeAWindowIsParkedAgain() async throws {
            let manager = try await startedManager()
            try manager.run("send 2 --window \(id(0))")
            try await settle(seconds: 1.5)
            let state = directory.appending(path: "state.json")
            try FileManager.default.removeItem(at: state)
            // Its app brings it back without a command.
            windows[0].setFrameOrigin(NSPoint(x: 260, y: 240))
            try await settle(seconds: 0.2)
            manager.appChanged(getpid())
            try await settle(seconds: 1.5)
            expect(!isReachable(0))
            expect(storage.load()?.windows.contains { $0.id == id(0) && $0.parked } == true)
            manager.stop()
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
            let actions = { manager.journal.entries.flatMap(\.actions) }
            expect(actions().contains("open \(opened.rawValue)"), "\(actions())")
            // The others were there before.
            expect(!actions().contains("open \(id(0))"), "\(actions())")
            windows.removeLast().close()
            try await settle()
            expect(manager.state.windows[opened] == nil)
            expect(actions().contains("close \(opened.rawValue)"), "\(actions())")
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

        func aSendTakesTheWindowThatWasJustChosen() async throws {
            let manager = try await startedManager(environment(frontmost: { getpid() }))
            NSApplication.shared.activate()
            windows[0].makeKeyAndOrderFront(nil)
            try await settle()
            // macOS reports this only after the command.
            windows[1].makeKeyAndOrderFront(nil)
            try manager.run("send web")
            expect(workspace(1, manager) == "web", workspace(1, manager))
            expect(workspace(0, manager) == "1", workspace(0, manager))
            manager.stop()
        }

        func aShortcutRunsItsCommand() async throws {
            var pressed: [Binding] = []
            // Another copy of the tests can hold the shortcut of the test below.
            guard let shortcut = Shortcut("control+option+f19") else { throw Failure("not valid") }
            let table = [(shortcut, Binding.command(.previous))]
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
            expect(pressed == [.command(.previous)], "\(pressed)")
        }

        func aChangedRuleAppliesAtOnceAndAfterARestart() async throws {
            guard let app = AppID("test"), let shortcut = Shortcut("control+option+f20") else {
                throw Failure("not valid")
            }
            let manager = try await startedManager()
            try manager.change(.rule(app, Workspace("web")), trigger: "test")
            try manager.change(.shortcut(shortcut, .previous), trigger: "test")
            // The same shortcut again, which macOS refuses while the first one is held.
            try manager.change(.shortcut(shortcut, .previous), trigger: "test")
            windows.append(makeWindow(x: 400, y: 300))
            try await settle()
            let opened = WindowID(rawValue: id(3))
            expect(manager.state.windows[opened]?.workspace.name == "web")
            manager.stop()
            let next = try await startedManager()
            expect(next.settings == manager.settings)
            expect(next.settings.shortcuts == [shortcut: .command(.previous)])
            try next.change(.shortcut(shortcut, nil), trigger: "test")
            expect(next.settings.shortcuts.isEmpty)
            next.stop()
        }

        func anEditedFileAppliesOnReload() async throws {
            let manager = try await startedManager()
            let file = storage.settingsFile
            try storage.writeSettings(Data(#"{"rules": {"test": "web"}}"#.utf8))
            try manager.reload(cause: "client", trigger: "reload")
            windows.append(makeWindow(x: 400, y: 300))
            try await settle()
            let opened = WindowID(rawValue: id(3))
            expect(manager.state.windows[opened]?.workspace.name == "web")
            let before = manager.settings
            try Data("{".utf8).write(to: file)
            var isRefused = false
            do {
                try manager.reload(cause: "client", trigger: "reload")
            } catch {
                isRefused = true
            }
            expect(isRefused && manager.settings == before)
            manager.stop()
        }

        func theMenuSwitchesSendsAndFocuses() async throws {
            let manager = try await startedManager()
            let menu = MenuBar(
                source: .init(
                    content: { manager.menuContent() }, problems: { [.stageManager] },
                    windows: { manager.menuWindows() },
                    perform: { _ = try? manager.perform($0, cause: "menu", trigger: "test") },
                    reload: {}, openSettings: {}, showSteps: {}, copyDiagnostics: {},
                    update: { .init(version: "9.9.9", how: "Test") }, quit: {}))
            menu.show(manager.menuTitle())
            func choose(_ prefix: String, in submenu: String? = nil) {
                menu.menuNeedsUpdate(menu.menu)
                var chosen = menu.menu
                if let submenu {
                    guard let found = chosen.items.first(where: { $0.title == submenu })?.submenu
                    else { return expect(false, "no menu \(submenu)") }
                    chosen = found
                    chosen.delegate?.menuNeedsUpdate?(chosen)
                }
                guard let index = chosen.items.firstIndex(where: { $0.title.hasPrefix(prefix) })
                else { return expect(false, "no item \(prefix) in \(chosen.items.map(\.title))") }
                chosen.performActionForItem(at: index)
            }
            try manager.run("send web --window \(id(0))")
            choose("web")
            try await settle()
            expect([isReachable(0), isReachable(1), isReachable(2)] == [true, false, false])
            choose("Test – cajon test", in: "Windows")
            expect(manager.state.focused != nil)
            try manager.run("focus \(id(0))")
            choose("1", in: "Send Window To")
            try await settle()
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "1")
            expect(!isReachable(0))
            expect(menu.menu.items.first?.title.hasPrefix("Stage Manager is on") == true)
            let titles = menu.menu.items.map(\.title)
            expect(titles.last == "Quit", "\(titles)")
            expect(titles.contains("Update Available: 9.9.9"), "\(titles)")
            expect(titles.contains("Version \(Installation.version)"), "\(titles)")
            expect(titles.contains("Copy Diagnostics"), "\(titles)")
            expect(manager.diagnostics().contains("- Keyboard layout: com.apple."))
            manager.stop()
        }

        func theStepsFitAndTheirButtonsWork() async throws {
            let place = PermissionHelp.place(of: "/Applications/cajon.app")
            for help in [
                PermissionHelp.missing(hasSwitch: true, place: place),
                .missing(hasSwitch: false, place: place),
                .incomplete("macOS does not let cajon control: Mail, Notes."),
            ] {
                var chosen: [String] = []
                let view = PermissionWindow.view(
                    help, open: { chosen.append("open") }, later: { chosen.append("later") })
                view.frame.size = view.fittingSize
                view.layoutSubtreeIfNeeded()
                func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
                for label in all(view).compactMap({ $0 as? NSTextField }) {
                    expect(
                        label.frame.height >= label.intrinsicContentSize.height, label.stringValue)
                }
                for button in all(view).compactMap({ $0 as? NSButton }) { button.performClick(nil) }
                expect(chosen.sorted() == ["later", "open"], "\(chosen)")
            }
        }

        func initRunsWhenItManagesAndAgainOnReload() async throws {
            let result = directory.appending(path: "result")
            let program = "#!/bin/sh\necho started >> '\(result.path)'\n"
            try storage.writeSettings(Data("{}".utf8))
            try Data(program.utf8).write(to: storage.initFile)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: storage.initFile.path)
            func starts() -> Int {
                let text = try? String(contentsOf: result, encoding: .utf8)
                return text?.split(separator: "\n").count ?? 0
            }
            let manager = try await startedManager()
            expect(starts() == 1, "\(starts())")
            // It would never end if `init` started itself again.
            try manager.reload(cause: "client", trigger: "reload", isFromInit: true)
            try await settle()
            expect(starts() == 1, "\(starts())")
            try manager.reload(cause: "client", trigger: "reload")
            try await settle()
            expect(starts() == 2, "\(starts())")
            try Data("#!/bin/sh\nexit 3\n".utf8).write(to: storage.initFile)
            try manager.reload(cause: "client", trigger: "reload")
            try await settle()
            let problems = manager.diagnose().problems
            expect(problems.first?.message == "`init` ended with status 3.", "\(problems)")
            expect(manager.menuTitle().hasProblem)
            manager.stop()
        }

        /// Serves its own windows, to try the commands without the permission.
        func serve() -> Never {
            for (window, title) in zip(windows, ["Invoice.pdf", "Budget 2027", "Team chat"]) {
                window.title = title
            }
            Runner(environment: environment()).run(watchingOtherApps: false)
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

        func nothingIsForgottenBehindTheLockScreen() async throws {
            var isLocked = false
            let manager = try await startedManager(environment(isLocked: { isLocked }))
            try manager.run("send web --window \(id(0))")
            try await settle()
            isLocked = true
            let closed = WindowID(rawValue: id(2))
            windows.removeLast().close()
            manager.checkEverything(trigger: "wake")
            try await settle()
            expect(manager.state.windows.count == 3)
            isLocked = false
            manager.checkEverything(trigger: "unlocked")
            try await settle()
            expect(manager.state.windows[closed] == nil)
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "web")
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
            expect(frames() == before, "\(frames()), not \(before)")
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
            expect(frames() == before, "\(frames()), not \(before)")
            other = nil
            manager.evaluate()
            expect(manager.standby == nil)
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "2")
            manager.stop()
        }

        /// The 5-second check checks the permission, but looks for another manager only in standby.
        func aQuickLookLeavesAnotherManagerAloneWhileManaging() async throws {
            let before = frames()
            var other: String?
            var looks = 0
            let manager = try await startedManager(
                environment(otherManager: {
                    looks += 1
                    return other
                }))
            looks = 0
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            other = "AeroSpace"
            manager.evaluate(lookingForOtherManager: false)
            expect(looks == 0, "\(looks)")
            expect(manager.standby == nil)
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "2")
            manager.evaluate()
            expect(looks == 1, "\(looks)")
            expect(manager.standby == .otherManager("AeroSpace"))
            try await settle()
            expect(frames() == before, "\(frames()), not \(before)")
            // In standby it looks before it starts to manage.
            manager.evaluate(lookingForOtherManager: false)
            expect(looks == 2, "\(looks)")
            expect(manager.standby == .otherManager("AeroSpace"))
            other = nil
            manager.evaluate(lookingForOtherManager: false)
            expect(looks == 3, "\(looks)")
            expect(manager.standby == nil)
            try await settle()
            expect(manager.state.windows[WindowID(rawValue: id(0))]?.workspace.name == "2")
            manager.stop()
        }

        func aLostPermissionIsNotFatalWhileAnotherManagerStarts() async throws {
            let before = frames()
            var isTrusted = true
            var other: String?
            let manager = try await startedManager(
                environment(otherManager: { other }, isTrusted: { isTrusted }))
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            isTrusted = false
            other = "AeroSpace"
            manager.evaluate()
            expect(manager.standby == .noPermission)
            expect(!isReachable(0))
            // With the permission back, the window returns although cajon still waits.
            isTrusted = true
            manager.evaluate()
            try await settle()
            expect(manager.standby == .otherManager("AeroSpace"))
            expect(frames() == before, "\(frames()), not \(before)")
        }

        func aCrashBeforeAnotherManagerStartsLosesNoWindow() async throws {
            let before = frames()
            do {
                let killed = try await startedManager()
                try killed.run("send 2 --window \(id(0))")
                try await settle()
            }
            let next = Manager(environment: environment(otherManager: { "AeroSpace" }))
            next.start()
            try await settle()
            expect(next.standby == .otherManager("AeroSpace"))
            expect(frames() == before, "\(frames()), not \(before)")
        }

        func aCrashBehindTheLockScreenLosesNoWindow() async throws {
            let before = frames()
            do {
                let killed = try await startedManager()
                try killed.run("send 2 --window \(id(0))")
                try await settle()
            }
            // It starts again behind the lock screen, and then another manager does.
            var isLocked = true
            var other: String?
            let next = Manager(
                environment: environment(otherManager: { other }, isLocked: { isLocked }))
            next.start()
            other = "AeroSpace"
            next.evaluate()
            expect(next.standby == .otherManager("AeroSpace"))
            isLocked = false
            next.evaluate(lookingForOtherManager: false)
            try await settle()
            expect(frames() == before, "\(frames()), not \(before)")
            next.stop()
        }

        /// The file still says that the window is parked, and that is no longer true.
        func aWindowMovedAfterAnUnlockStaysWhenAnotherManagerStarts() async throws {
            do {
                let killed = try await startedManager()
                try killed.run("send 2 --window \(id(0))")
                try await settle()
            }
            var isLocked = true
            var other: String?
            let next = Manager(
                environment: environment(otherManager: { other }, isLocked: { isLocked }))
            next.start()
            isLocked = false
            next.checkEverything(trigger: "unlocked")
            try await settle()
            // Nothing can be saved from now on.
            let state = directory.appending(path: "state.json")
            let saved = try Data(contentsOf: state)
            other = "AeroSpace"
            next.evaluate()
            try saved.write(to: state)
            windows[0].setFrameOrigin(NSPoint(x: 260, y: 240))
            try await settle()
            let moved = frames()
            next.evaluate(lookingForOtherManager: false)
            try await settle()
            expect(frames() == moved, "\(frames()), not \(moved)")
            next.stop()
        }

        /// An app can need some time to answer after the unlock.
        func anAppThatIsMissingAfterAnUnlockLosesNoWindow() async throws {
            let before = frames()
            do {
                let killed = try await startedManager()
                try killed.run("send 2 --window \(id(0))")
                try await settle()
            }
            var isLocked = true
            var isListed = false
            var other: String?
            var limited = environment(otherManager: { other }, isLocked: { isLocked })
            let applications = limited.applications
            limited.applications = { isListed ? applications() : [] }
            let next = Manager(environment: limited)
            next.start()
            isLocked = false
            next.checkEverything(trigger: "unlocked")
            // Another manager starts before the app is back.
            other = "AeroSpace"
            next.evaluate()
            expect(next.standby == .otherManager("AeroSpace"))
            isListed = true
            next.evaluate(lookingForOtherManager: false)
            try await settle()
            expect(frames() == before, "\(frames()), not \(before)")
            next.stop()
        }

        func aWindowStaysOnScreenWhenItsPlaceCannotBeSaved() async throws {
            let manager = try await startedManager()
            let before = frames()
            let file = directory.appending(path: "state.json")
            try FileManager.default.removeItem(at: file)
            // Nothing can replace a folder that has something in it.
            try FileManager.default.createDirectory(
                at: file.appending(path: "x"), withIntermediateDirectories: true)
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            expect(frames() == before)
            expect(manager.diagnose().problems.map(\.code).contains("not_saved"))
            try FileManager.default.removeItem(at: file)
            try manager.run("send 2 --window \(id(1))")
            try await settle()
            expect(!isReachable(0))
            expect(!isReachable(1))
            manager.stop()
        }

        // MARK: - Displays
        //
        // These add displays to the Mac, so `window-tests displays` runs them only when asked.

        func aWindowOnTheOtherDisplayParksWithItAndReturnsToIt() async throws {
            try await connect()
            let manager = try await startedManager()
            place(0, x: 500, y: 150)
            try await checkAgain(manager)
            let docked = position(0)
            expect(workspace(0, manager) == "10", workspace(0, manager))
            try await disconnect(manager)
            expect(!isReachable(0), "the window stayed on screen")
            expect(isReachable(1))
            try manager.run("workspace 10")
            try await settle()
            expect(isReachable(0), "the window stayed parked")
            try await connect()
            try await checkTwice(manager)
            expect(position(0) == docked, "\(position(0)), not \(docked)")
            expect(isReachable(1), "the main display stayed empty")
            expect(manager.state.shown.map(\.name) == ["1", "10"])
            manager.stop()
        }

        func aWindowSentAwayWithoutTheDisplayStaysOnTheMainOne() async throws {
            try await connect()
            let manager = try await startedManager()
            place(0, x: 500, y: 150)
            try await checkAgain(manager)
            try await disconnect(manager)
            try manager.run("send 2 --window \(id(0))")
            // macOS shows the window again, where it was last with these displays.
            try await connect()
            try await checkTwice(manager)
            expect(!isReachable(0), "a parked window appeared")
            expect(workspace(0, manager) == "2", workspace(0, manager))
            try manager.run("workspace 2")
            try await settle()
            expect(display(0) == 0, "\(position(0))")
            manager.stop()
        }

        func eachDisplayKeepsItsOwnWorkspace() async throws {
            try await connect()
            let manager = try await startedManager()
            place(0, x: 500, y: 150)
            try await checkAgain(manager)
            try manager.run("send 2 --window \(id(1))")
            for name in ["2", "empty", "10", "1", "2"] { try manager.run("workspace \(name)") }
            try await settle()
            expect([isReachable(0), isReachable(1), isReachable(2)] == [true, true, false])
            try manager.run("send 10 --window \(id(1))")
            try await settle()
            expect(display(1) == 1, "\(position(1))")
            try manager.run("send 2 --window \(id(0))")
            try await settle()
            expect(display(0) == 0, "\(position(0))")
            let report = manager.report()
            expect(report.displays.map(\.workspace) == ["2", "10"])
            expect(report.displays.map(\.main) == [true, false])
            expect(report.workspaces.filter(\.visible).map(\.name) == ["2", "10"])
            expect(manager.diagnose().problems.map(\.code).contains("windows_misplaced") == false)
            manager.stop()
        }

        func theWindowsMoveToANewMainDisplayAndFillIt() async throws {
            guard let small = NSScreen.main?.visibleFrame else { throw Failure("no display") }
            windows[0].setFrame(small, display: true)
            let manager = try await startedManager()
            try manager.run("send 2 --window \(id(1))")
            let before = shownFrame(0)
            try await connect()
            try makeMain()
            try await settle(seconds: 2)
            try await checkTwice(manager)
            let layout = System.layout()
            expect(manager.state.shown.map(\.name) == ["1", "10"])
            expect(display(0) == 0 && display(2) == 0, "\(position(0)), \(position(2))")
            expect(workspace(0, manager) == "1", workspace(0, manager))
            let frame = shownFrame(0)
            if let frame, let main = layout.displays.first {
                expect(!layout.isTooSmall(frame, for: main.usable), "\(frame) in \(main.usable)")
            }
            // It was parked during the change.
            try manager.run("workspace 2")
            try await settle()
            expect(display(1) == 0, "\(position(1))")
            try manager.run("workspace 1")
            try await disconnect(manager)
            // macOS puts it back by itself, and can make it a point smaller.
            let after = shownFrame(0)
            if let after, let before {
                expect(after.isAt(before), "\(after), not \(before)")
                expect(!System.layout().isTooSmall(after, for: before), "\(after), not \(before)")
            } else {
                expect(false, "the window is gone")
            }
            expect(isReachable(2) && !isReachable(1))
            // The second time, both places are known, and the window is parked with the small size.
            try manager.run("send 3 --window \(id(0))")
            try await connect()
            try makeMain()
            try await settle(seconds: 2)
            try await checkTwice(manager)
            try manager.run("workspace 3")
            try await settle()
            let again = shownFrame(0)
            if let again, let main = System.layout().displays.first {
                expect(!System.layout().isTooSmall(again, for: main.usable), "\(again)")
            }
            manager.stop()
        }

        func aRuleOpensAWindowOnTheOtherDisplay() async throws {
            try await connect()
            let ten = Workspace("10")
            let manager = try await startedManager(
                environment(rules: ten.map { ["test": $0] } ?? [:]))
            windows.append(makeWindow(x: 300, y: 300))
            try await settle(seconds: 1.5)
            manager.noteWindows()
            expect(workspace(3, manager) == "10", workspace(3, manager))
            expect(display(3) == 1, "\(position(3))")
            manager.stop()
        }

        func aRuleMovesAnOpenWindowWhenItStarts() async throws {
            try await connect()
            let ten = Workspace("10")
            let manager = try await startedManager(
                environment(rules: ten.map { ["test": $0] } ?? [:]))
            try await settle()
            manager.noteWindows()
            for index in 0..<3 {
                expect(workspace(index, manager) == "10", workspace(index, manager))
                expect(display(index) == 1, "\(position(index))")
            }
            manager.stop()
        }

        func aMinimizedWindowReturnsOnTheDisplayWhereItWasSent() async throws {
            try await connect()
            let manager = try await startedManager()
            windows[0].miniaturize(nil)
            try await settle(seconds: 1.5)
            try manager.run("send 10 --window \(id(0))")
            windows[0].deminiaturize(nil)
            try await settle(seconds: 2.5)
            manager.noteWindows()
            expect(workspace(0, manager) == "10", workspace(0, manager))
            expect(display(0) == 1, "\(position(0))")
            manager.stop()
        }

        func aWindowThatCannotMoveKeepsTheWorkspaceWhereItIs() async throws {
            windows[0].close()
            let stuck = StuckWindow(
                contentRect: NSRect(x: 200, y: 200, width: 300, height: 180),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            stuck.isReleasedWhenClosed = false
            stuck.orderFrontRegardless()
            windows[0] = stuck
            try await connect()
            let manager = try await startedManager()
            stuck.isStuck = true
            try manager.run("send 10 --window \(id(0))")
            for _ in 0..<3 { try await checkAgain(manager) }
            expect(display(0) == 0, "\(position(0))")
            expect(workspace(0, manager) == "1", workspace(0, manager))
            let window = manager.report().windows.first { $0.id == id(0) }
            expect(window?.parked == false)
            manager.stop()
        }

        func aShortDisconnectionIsNotADrag() async throws {
            try await connect()
            let manager = try await startedManager()
            place(0, x: 500, y: 150)
            try await checkAgain(manager)
            // macOS moves the window, reports it, and has the same displays again before the check.
            manager.displaysChanged()
            windows[0].setFrameOrigin(windows[2].frame.origin)
            try await settle(seconds: 0.5)
            manager.noteWindows()
            expect(workspace(0, manager) == "10", workspace(0, manager))
            try await checkTwice(manager)
            expect(workspace(0, manager) == "10", workspace(0, manager))
            expect(display(0) == 1, "\(position(0))")
            manager.stop()
        }

        func aWindowFilledJustBeforeItIsSentFillsTheOtherDisplay() async throws {
            try await connect()
            let manager = try await startedManager()
            guard let main = NSScreen.main?.visibleFrame else { throw Failure("no display") }
            windows[0].setFrame(main, display: true)
            try await settle()
            try manager.run("send 10 --window \(id(0))")
            try await settle()
            let layout = System.layout()
            if let frame = shownFrame(0) {
                let usable = layout.displays[1].usable
                expect(!layout.isTooSmall(frame, for: usable), "\(frame) in \(usable)")
            }
            manager.stop()
        }

        func aCrashKeepsTheSizeForTheNextDisplay() async throws {
            guard let small = NSScreen.main?.visibleFrame else { throw Failure("no display") }
            try await connect()
            try makeMain()
            try await settle(seconds: 2)
            do {
                let killed = try await startedManager()
                if let main = System.layout().displays.first?.usable {
                    windows[0].setFrame(
                        NSRect(x: 0, y: 0, width: main.width, height: main.height), display: true)
                }
                try await checkAgain(killed)
                try await disconnect(killed)
                windows[0].setFrame(small, display: true)
                try await checkAgain(killed)
                try killed.run("send 3 --window \(id(0))")
                try await connect()
                try makeMain()
                try await settle(seconds: 2)
                try await checkTwice(killed)
                // It is released here, with the window parked in the small size.
            }
            let next = try await startedManager()
            try next.run("workspace 3")
            try await settle()
            let layout = System.layout()
            if let frame = shownFrame(0),
                let usable = layout.displays.first?.usable
            {
                expect(!layout.isTooSmall(frame, for: usable), "\(frame) in \(usable)")
            }
            next.stop()
        }

        func aResolutionChangeLosesNoWindow() async throws {
            try await connect()
            let manager = try await startedManager()
            place(0, x: 1_400, y: 700)
            place(1, x: 1_300, y: 600)
            try await checkAgain(manager)
            try manager.run("send 2 --window \(id(0))")
            for (width, height) in [(1_280, 720), (1_920, 1_080), (1_280, 720)] {
                resize(width: UInt32(width), height: UInt32(height))
                try await settle(seconds: 2)
                try await checkTwice(manager)
                expect(!isReachable(0) && isReachable(1) && isReachable(2))
                expect(display(1) == 1, "\(position(1))")
            }
            try manager.run("workspace 2")
            try await settle()
            expect(isReachable(0) && isReachable(1) && !isReachable(2))
            manager.stop()
        }

        func aKilledManagerRestoresWithoutTheDisplay() async throws {
            try await connect()
            do {
                let killed = try await startedManager()
                place(0, x: 500, y: 150)
                try await checkAgain(killed)
                try killed.run("send 2 --window \(id(0))")
                try await settle()
            }
            autoreleasepool { displays = [] }
            try await settle(seconds: 2)
            let next = try await startedManager()
            next.stop()
            try await settle()
            expect((0..<3).allSatisfy(isReachable))
        }

        private func connect() async throws {
            let before = System.layout().displays.count
            try autoreleasepool { try addDisplay() }
            try await settle(seconds: 3)
            guard System.layout().displays.count == before + 1 else {
                throw Failure("the virtual display did not connect")
            }
        }

        /// Nothing else may keep the display, or it stays connected.
        private func addDisplay() throws {
            let descriptor = CGVirtualDisplayDescriptor()
            descriptor.name = "cajon test"
            descriptor.vendorID = 0x3456
            descriptor.productID = 0x1234
            descriptor.serialNum = 1
            descriptor.maxPixelsWide = 3_840
            descriptor.maxPixelsHigh = 2_160
            descriptor.sizeInMillimeters = CGSize(width: 600, height: 340)
            descriptor.queue = .main
            guard let display = CGVirtualDisplay(descriptor: descriptor) else {
                throw Failure("no virtual display")
            }
            displays.append(display)
            resize(width: 1_920, height: 1_080)
        }

        private func resize(width: UInt32, height: UInt32) {
            let settings = CGVirtualDisplaySettings()
            settings.modes = [CGVirtualDisplayMode(width: width, height: height, refreshRate: 60)]
            expect(autoreleasepool { displays.last?.apply(settings) } == true)
        }

        private func disconnect(_ manager: Manager) async throws {
            autoreleasepool { displays = [] }
            try await settle(seconds: 2)
            expect(System.layout().displays.count == 1, "the display is still connected")
            try await checkTwice(manager)
        }

        /// Puts the virtual display at the origin, which makes it the main one.
        private func makeMain() throws {
            guard let id = autoreleasepool(invoking: { displays.last?.displayID }) else {
                throw Failure("no virtual display")
            }
            let old = CGMainDisplayID()
            var change: CGDisplayConfigRef?
            // The pointer is used only during the call.
            guard unsafe CGBeginDisplayConfiguration(&change) == .success else {
                throw Failure("the displays cannot change")
            }
            let height = Int32(CGDisplayBounds(id).height)
            guard unsafe CGConfigureDisplayOrigin(change, id, 0, 0) == .success,
                // Below, as a laptop under its monitor.
                unsafe CGConfigureDisplayOrigin(change, old, 200, height) == .success,
                unsafe CGCompleteDisplayConfiguration(change, .forAppOnly) == .success,
                CGMainDisplayID() == id
            else { throw Failure("the display did not become the main one") }
        }

        /// What the program does after macOS reports a display change.
        private func checkTwice(_ manager: Manager) async throws {
            manager.checkEverything(trigger: "displays changed")
            try await settle(seconds: 3)
            try await checkAgain(manager)
        }

        /// Notices what macOS does not report, such as a window that was dragged.
        private func checkAgain(_ manager: Manager) async throws {
            try await settle()
            manager.checkEverything(trigger: "displays changed")
            try await settle()
        }

        /// Puts a window at a distance from the top left corner of the virtual display.
        private func place(_ index: Int, x: Double, y: Double) {
            let id = autoreleasepool { displays.last?.displayID } ?? CGMainDisplayID()
            let bounds = CGDisplayBounds(id)
            let height = CGDisplayBounds(CGMainDisplayID()).height
            windows[index].setFrameTopLeftPoint(
                NSPoint(x: bounds.minX + x, y: height - bounds.minY - y))
        }

        /// The display of a window, by its place in the layout.
        private func display(_ index: Int) -> Int? {
            shownFrame(index).flatMap {
                System.layout().display(under: $0)
            }
        }

        private func workspace(_ index: Int, _ manager: Manager) -> String {
            manager.state.windows[WindowID(rawValue: id(index))]?.workspace.name ?? "none"
        }

        private func position(_ index: Int) -> [Double] {
            guard let frame = shownFrame(index) else {
                return []
            }
            return [frame.x, frame.y]
        }

        func aSlowAppHoldsUpASwitchOnlyForAMoment() async throws {
            for window in windows { window.close() }
            let slow = (0..<8).map { index in
                let window = StuckWindow(
                    contentRect: NSRect(x: 100 + 60 * index, y: 200, width: 300, height: 180),
                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.tabbingMode = .disallowed
                window.orderFrontRegardless()
                return window
            }
            windows = slow
            let manager = try await startedManager()
            let before = frames()
            for window in slow { window.delay = 0.2 }
            try manager.run("workspace 2")
            let entry = manager.journal.entries.last { $0.trigger == "workspace 2" }
            let results = entry?.calls?.map(\.result) ?? []
            expect(results.contains("over_limit"), "\(results)")
            // Without the limit, eight windows take at least 1600 ms.
            expect((500..<1_500).contains(entry?.ms ?? 0), "\(entry?.ms ?? 0) ms")
            expect(windows.indices.contains(where: isReachable))
            // The rest follows by itself.
            try await settle(seconds: 5)
            expect(!windows.indices.contains(where: isReachable))
            // A quit has no later, so it waits for every window.
            try manager.run("workspace 1")
            let calls = manager.journal.entries.last { $0.trigger == "workspace 1" }?.calls ?? []
            expect(calls.contains { $0.result == "over_limit" })
            expect(calls.contains { $0.call == "frontmost" && $0.result == "ok" }, "no keyboard")
            manager.stop()
            try await settle()
            expect(frames() == before, "\(frames()), not \(before)")
        }

        /// It runs without other copies of the tests, because their windows cover these.
        func aParkedWindowIsCovered() async throws {
            let manager = try await startedManager()
            let cover = ParkedCover()
            func isVisible(_ index: Int) -> Bool {
                windows[index].occlusionState.contains(.visible)
            }
            try manager.run("send 2 --window \(id(0))")
            try await settle(seconds: 2)
            expect(isVisible(0), "macOS hides the strip without a cover")
            cover.show(over: manager.parkedStrips())
            expect(cover.panels.count == 1, "\(cover.panels.map(\.frame))")
            expect(cover.panels.allSatisfy { $0.frame.width <= 4 && $0.isVisible })
            try await settle(seconds: 2)
            expect(!isVisible(0), "\(cover.panels.map(\.frame))")
            expect(isVisible(2))
            expect(manager.state.windows.count == 3)
            try manager.run("send 1 --window \(id(0))")
            cover.show(over: manager.parkedStrips())
            expect(cover.panels.isEmpty)
            try await settle(seconds: 2)
            expect(isVisible(0))
            manager.stop()
        }

        // MARK: - Helpers

        private func makeWindow(x: Double, y: Double) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: x, y: y, width: 300, height: 180),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
                defer: false)
            window.title = "cajon test"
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
            otherManager: @escaping () -> String? = { nil },
            isLocked: @escaping () -> Bool = { false },
            isTrusted: @escaping () -> Bool = { true }
        ) -> Manager.Environment {
            let app = Manager.AppInfo(pid: getpid(), bundleID: "test", name: "Test")
            return Manager.Environment(
                storage: CommandLine.arguments.contains("serve") ? .standard : storage,
                settings: Settings(
                    initialWorkspace: Settings.standard.initialWorkspace, rules: rules,
                    shortcuts: [:]),
                applications: { [app] }, frontmost: frontmost,
                isTrusted: isTrusted, otherManager: otherManager, isLocked: isLocked,
                keyboardLayout: System.keyboardLayout, leaveFocus: {})
        }

        private func id(_ index: Int) -> UInt32 { UInt32(windows[index].windowNumber) }

        private func frames() -> [CGRect] { windows.map(\.frame) }

        /// Asks the window server, not the window.
        private func shownFrame(_ index: Int) -> Frame? {
            let number = WindowID(rawValue: id(index))
            return System.windowFrames(of: [number])[number]
        }

        /// Asks the window server, not the window, where the window is.
        private func isReachable(_ index: Int) -> Bool {
            shownFrame(index)?
                .isReachable(on: System.layout().frames) ?? false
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

    /// Ignores every request to move, or takes its time, as some apps do.
    final class StuckWindow: NSWindow {
        var isStuck = false
        /// In seconds, for each move.
        var delay = 0.0
        private var isMoving = false

        /// One of these can call another one.
        private func move(_ body: () -> Void) {
            guard !isStuck else { return }
            let isFirst = !isMoving
            isMoving = true
            defer { if isFirst { isMoving = false } }
            if isFirst, delay > 0 { Thread.sleep(forTimeInterval: delay) }
            body()
        }

        override func setFrameOrigin(_ point: NSPoint) {
            move { super.setFrameOrigin(point) }
        }

        override func setFrame(_ frame: NSRect, display: Bool) {
            move { super.setFrame(frame, display: display) }
        }

        override func setFrameTopLeftPoint(_ point: NSPoint) {
            move { super.setFrameTopLeftPoint(point) }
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
            ("aReplyHasTheNewFrameAtOnce", WindowTests.aReplyHasTheNewFrameAtOnce),
            ("aKilledManagerLosesNoWindow", WindowTests.aKilledManagerLosesNoWindow),
            (
                "aPlaceIsSavedAgainBeforeAWindowIsParkedAgain",
                WindowTests.aPlaceIsSavedAgainBeforeAWindowIsParkedAgain
            ),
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
            (
                "aSendTakesTheWindowThatWasJustChosen",
                WindowTests.aSendTakesTheWindowThatWasJustChosen
            ),
            ("aShortcutRunsItsCommand", WindowTests.aShortcutRunsItsCommand),
            (
                "aChangedRuleAppliesAtOnceAndAfterARestart",
                WindowTests.aChangedRuleAppliesAtOnceAndAfterARestart
            ),
            ("theMenuSwitchesSendsAndFocuses", WindowTests.theMenuSwitchesSendsAndFocuses),
            ("theStepsFitAndTheirButtonsWork", WindowTests.theStepsFitAndTheirButtonsWork),
            ("anEditedFileAppliesOnReload", WindowTests.anEditedFileAppliesOnReload),
            (
                "initRunsWhenItManagesAndAgainOnReload",
                WindowTests.initRunsWhenItManagesAndAgainOnReload
            ),
            ("aNormalQuitIsNotACrash", WindowTests.aNormalQuitIsNotACrash),
            ("aMinimizedWindowIsLeftAlone", WindowTests.aMinimizedWindowIsLeftAlone),
            (
                "nothingIsForgottenBehindTheLockScreen",
                WindowTests.nothingIsForgottenBehindTheLockScreen
            ),
            (
                "repeatedCrashesReturnEveryWindowAndStop",
                WindowTests.repeatedCrashesReturnEveryWindowAndStop
            ),
            (
                "anotherManagerMakesItWaitWithEveryWindowBack",
                WindowTests.anotherManagerMakesItWaitWithEveryWindowBack
            ),
            (
                "aQuickLookLeavesAnotherManagerAloneWhileManaging",
                WindowTests.aQuickLookLeavesAnotherManagerAloneWhileManaging
            ),
            (
                "aLostPermissionIsNotFatalWhileAnotherManagerStarts",
                WindowTests.aLostPermissionIsNotFatalWhileAnotherManagerStarts
            ),
            (
                "aCrashBeforeAnotherManagerStartsLosesNoWindow",
                WindowTests.aCrashBeforeAnotherManagerStartsLosesNoWindow
            ),
            (
                "aCrashBehindTheLockScreenLosesNoWindow",
                WindowTests.aCrashBehindTheLockScreenLosesNoWindow
            ),
            (
                "aWindowMovedAfterAnUnlockStaysWhenAnotherManagerStarts",
                WindowTests.aWindowMovedAfterAnUnlockStaysWhenAnotherManagerStarts
            ),
            (
                "anAppThatIsMissingAfterAnUnlockLosesNoWindow",
                WindowTests.anAppThatIsMissingAfterAnUnlockLosesNoWindow
            ),
            (
                "aSlowAppHoldsUpASwitchOnlyForAMoment",
                WindowTests.aSlowAppHoldsUpASwitchOnlyForAMoment
            ),
            (
                "aWindowStaysOnScreenWhenItsPlaceCannotBeSaved",
                WindowTests.aWindowStaysOnScreenWhenItsPlaceCannotBeSaved
            ),
        ]

        static let displays: [(String, (WindowTests) -> () async throws -> Void)] = [
            ("aParkedWindowIsCovered", WindowTests.aParkedWindowIsCovered),
            (
                "aWindowOnTheOtherDisplayParksWithItAndReturnsToIt",
                WindowTests.aWindowOnTheOtherDisplayParksWithItAndReturnsToIt
            ),
            (
                "aWindowSentAwayWithoutTheDisplayStaysOnTheMainOne",
                WindowTests.aWindowSentAwayWithoutTheDisplayStaysOnTheMainOne
            ),
            ("eachDisplayKeepsItsOwnWorkspace", WindowTests.eachDisplayKeepsItsOwnWorkspace),
            (
                "theWindowsMoveToANewMainDisplayAndFillIt",
                WindowTests.theWindowsMoveToANewMainDisplayAndFillIt
            ),
            ("aRuleOpensAWindowOnTheOtherDisplay", WindowTests.aRuleOpensAWindowOnTheOtherDisplay),
            ("aRuleMovesAnOpenWindowWhenItStarts", WindowTests.aRuleMovesAnOpenWindowWhenItStarts),
            (
                "aMinimizedWindowReturnsOnTheDisplayWhereItWasSent",
                WindowTests.aMinimizedWindowReturnsOnTheDisplayWhereItWasSent
            ),
            (
                "aWindowThatCannotMoveKeepsTheWorkspaceWhereItIs",
                WindowTests.aWindowThatCannotMoveKeepsTheWorkspaceWhereItIs
            ),
            ("aShortDisconnectionIsNotADrag", WindowTests.aShortDisconnectionIsNotADrag),
            (
                "aWindowFilledJustBeforeItIsSentFillsTheOtherDisplay",
                WindowTests.aWindowFilledJustBeforeItIsSentFillsTheOtherDisplay
            ),
            (
                "aCrashKeepsTheSizeForTheNextDisplay",
                WindowTests.aCrashKeepsTheSizeForTheNextDisplay
            ),
            ("aResolutionChangeLosesNoWindow", WindowTests.aResolutionChangeLosesNoWindow),
            (
                "aKilledManagerRestoresWithoutTheDisplay",
                WindowTests.aKilledManagerRestoresWithoutTheDisplay
            ),
        ]
    }

    private func serve() -> Never {
        // macOS lists the windows of a program only after its event loop starts.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in
            MainActor.assumeIsolated {
                do {
                    try WindowTests().serve()
                } catch {
                    fatalError("\(error)")
                }
            }
        }
        NSApplication.shared.run()
        exit(0)
    }

    @main
    struct Main {
        static func main() {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            var arguments = Array(CommandLine.arguments.dropFirst())
            var (part, parts) = (1, 1)
            if let flag = arguments.firstIndex(of: "--part") {
                // For example `--part 2/4`, because several copies can run at the same time.
                let numbers = arguments.dropFirst(flag + 1).first?.split(separator: "/")
                    .compactMap { Int($0) }
                guard let numbers, numbers.count == 2, 1...max(numbers[1], 1) ~= numbers[0] else {
                    fatalError("write a part like this: --part 2/4")
                }
                (part, parts) = (numbers[0], numbers[1])
                arguments.removeSubrange(flag...flag + 1)
            }
            let filter = arguments.first ?? ""
            if filter == "serve" { serve() }
            Task { [part, parts] in
                let chosen =
                    filter == "displays"
                    ? WindowTests.displays
                    : WindowTests.all.filter { filter.isEmpty || $0.0.contains(filter) }
                let tests = chosen.enumerated().filter { $0.offset % parts == part - 1 }
                    .map(\.element)
                for (name, test) in tests {
                    let before = failures
                    do {
                        try await test(try WindowTests())()
                    } catch {
                        expect(false, "threw \(error)")
                    }
                    print(failures == before ? "ok" : "FAILED", name)
                    // A display of this test needs a moment to disconnect.
                    if filter == "displays" { try? await Task.sleep(for: .seconds(3)) }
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

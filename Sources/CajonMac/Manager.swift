import AppKit
import CajonCore
import CajonProtocol

/// Performs in macOS what the core decides, and tells the core what macOS reports.
///
/// Everything runs on the main thread, one piece of work at a time.
final class Manager {
    /// Why the manager is running but not managing windows.
    enum Standby: Equatable {
        case noPermission
        case otherManager(String)
        case repeatedCrashes
    }

    /// An app as macOS lists it.
    struct AppInfo {
        let pid: pid_t
        let bundleID: String
        let name: String
    }

    /// What the manager takes from the system, so a test can limit it to its own windows.
    struct Environment {
        var storage: Storage
        var settings: Settings
        var shortcuts: [(Shortcut, Command)]
        var applications: () -> [AppInfo]
        var frontmost: () -> pid_t?
        var isTrusted: () -> Bool
        var otherManager: () -> String?
        /// Moves the keyboard away when the active workspace is empty.
        var leaveFocus: () -> Void
    }

    private final class App {
        let info: AppInfo
        let element: Element
        var observer: AppObserver?
        /// No calls until then, because the app did not answer in time.
        var pausedUntil: ContinuousClock.Instant?
        var pause = Duration.zero
        /// macOS does not let the manager control this app.
        var isDenied = false

        init(info: AppInfo) {
            self.info = info
            element = .application(info.pid)
        }
    }

    private struct Tracked {
        let element: Element
        let pid: pid_t
        /// Failed corrections in a row. The manager never fights an app forever.
        var corrections = 0
    }

    /// Long enough for a slow Mac, and short enough that a frozen manager comes back soon.
    private static let workLimit: UInt32 = 10
    private static let callTimeout: Float = 0.25
    /// How long macOS can still report the old focus after a change.
    private static let focusDelay = Duration.milliseconds(400)

    private let environment: Environment
    private let clock = ContinuousClock()
    let journal: Journal
    private(set) var state: State
    private(set) var standby: Standby? = .noPermission
    private(set) var lastCrash: Date?
    private var unfinishedStarts: [Date] = []
    private var apps: [pid_t: App] = [:]
    private var tracked: [WindowID: Tracked] = [:]
    /// Where each parked window returns to. A window is parked when it is here.
    private var returnFrames: [WindowID: Frame] = [:]
    /// Workspaces from the last run, until each window is found.
    private var remembered: [WindowID: SavedState.SavedWindow] = [:]
    private var shortcuts: ShortcutListener?
    private var changedApps: Set<pid_t> = []
    /// Windows that a rule sent away a moment ago. Their focus must not switch the workspace.
    private var sentByRule: [WindowID: ContinuousClock.Instant] = [:]
    private var ignoresParkedFocusUntil: ContinuousClock.Instant?
    private var calls: [CallRecord] = []
    private var isWorking = false

    /// Called after each piece of work that did something.
    var onEntry: (Entry) -> Void = { _ in }
    /// Called when the active workspace or the status can have changed.
    var onChange: () -> Void = {}

    init(environment: Environment) {
        self.environment = environment
        state = State(active: environment.settings.initialWorkspace)
        journal = Journal(file: environment.storage.journal)
    }

    // MARK: - Starting and stopping

    func start(now: Date = .now) {
        let saved = environment.storage.load()
        unfinishedStarts = (saved?.unfinishedStarts ?? []).filter {
            now.timeIntervalSince($0) < 60
        }
        lastCrash = saved?.unfinishedStarts.last
        let crashedRepeatedly = unfinishedStarts.count >= 3
        unfinishedStarts.append(now)
        if crashedRepeatedly {
            work(cause: "manager", trigger: "start after repeated crashes") {
                manage(from: saved)
                restoreEverything()
            }
            standDown(.repeatedCrashes)
        } else {
            evaluate()
        }
        // Count this start, also when it is not managing yet.
        if standby == nil { save() } else { updateSavedStarts(unfinishedStarts) }
        after(.seconds(60)) { manager in
            guard manager.standby != .repeatedCrashes else { return }
            manager.unfinishedStarts = [now]
            manager.save()
        }
    }

    /// Starts or stops managing when the permission or another manager changes.
    func evaluate() {
        guard standby != .repeatedCrashes else { return }
        if let other = environment.otherManager() {
            if standby == nil {
                work(cause: "manager", trigger: "another manager started") { restoreEverything() }
            }
            standDown(.otherManager(other))
        } else if !environment.isTrusted() {
            standDown(.noPermission)
        } else if standby != nil {
            standby = nil
            work(cause: "manager", trigger: "start") {
                manage(from: environment.storage.load())
            }
        }
    }

    /// Restores every window. The caller ends the program.
    func stop() {
        guard standby == nil else {
            updateSavedStarts([])
            return
        }
        work(cause: "manager", trigger: "quit") { restoreEverything() }
        unfinishedStarts = []
        save()
    }

    /// Changes only the starts, so the frames stay for the next run.
    private func updateSavedStarts(_ starts: [Date]) {
        guard var saved = environment.storage.load() else { return }
        saved.unfinishedStarts = starts
        write(saved)
    }

    private func manage(from saved: SavedState?) {
        standby = nil
        // Window numbers start again after a reboot.
        let saved = saved?.bootTime == Storage.bootTime ? saved : nil
        state = State(
            active: saved.flatMap { Workspace($0.active) } ?? environment.settings.initialWorkspace,
            previous: saved?.previous.flatMap { Workspace($0) })
        remembered = (saved?.windows ?? []).reduce(into: [:]) { windows, window in
            windows[WindowID(rawValue: window.id)] = window
        }
        // The core adds windows in the order they are reported, and these are the most recent.
        let order = (saved?.windows ?? []).enumerated().reduce(into: [pid_t: Int]()) {
            order, entry in
            order[entry.element.pid] = order[entry.element.pid] ?? entry.offset
        }
        let running = environment.applications().sorted {
            (order[$0.pid] ?? .max) < (order[$1.pid] ?? .max)
        }
        for app in running {
            alarm(Self.workLimit)
            add(app)
        }
        sentByRule = [:]
        // Show the workspace of the window in use before parking anything.
        _ = focusChange(ignoringDelay: true)
        settle()
        shortcuts = ShortcutListener(table: environment.shortcuts) {
            [weak self] shortcut, command in
            self?.pressed(shortcut, command)
        }
    }

    private func standDown(_ reason: Standby) {
        guard standby != reason else { return }
        standby = reason
        shortcuts = nil
        apps = [:]
        tracked = [:]
        returnFrames = [:]
        onChange()
    }

    // MARK: - Commands

    private func pressed(_ shortcut: Shortcut, _ command: Command) {
        _ = try? perform(command, cause: "shortcut", trigger: shortcut.name)
    }

    /// Carries out a command and reports it in the journal.
    func perform(_ command: Command, cause: String, trigger: String) throws(CommandError) {
        var failure: CommandError?
        work(cause: cause, trigger: trigger, isCommand: true) {
            do throws(CommandError) {
                carryOut(try state.perform(command))
                return "ok"
            } catch {
                failure = error
                return error.rawValue
            }
        }
        if let failure { throw failure }
    }

    // MARK: - Reports from macOS

    func appStarted(_ info: AppInfo) {
        guard standby == nil else { return }
        work(cause: "macos", trigger: "app started: \(info.bundleID)") { add(info) }
        // Many apps answer only some time after they start.
        for delay in [Duration.seconds(1), .seconds(3)] {
            after(delay) { $0.appChanged(info.pid) }
        }
    }

    func appQuit(_ pid: pid_t) {
        guard standby == nil, let app = apps.removeValue(forKey: pid) else { return }
        work(cause: "macos", trigger: "app quit: \(app.info.bundleID)") {
            let gone = state.focusOrder.filter { tracked[$0]?.pid == pid }
            // The focused window goes last, so that no window of the same app is focused.
            for id in gone.sorted(by: { $1 == state.focused && $0 != state.focused }) {
                forget(id)
            }
        }
    }

    /// Checks one app soon. Several reports in a row become one check.
    func appChanged(_ pid: pid_t) {
        guard standby == nil else { return }
        let isScheduled = !changedApps.isEmpty
        changedApps.insert(pid)
        guard !isScheduled else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.checkChangedApps() }
        }
    }

    /// Reads everything again, because macOS does not report every change.
    func checkEverything(trigger: String) {
        guard standby == nil else { return }
        work(cause: "macos", trigger: trigger) {
            for info in environment.applications() {
                alarm(Self.workLimit)
                add(info)
            }
            carryOut(focusChange())
            settle()
        }
    }

    private func checkChangedApps() {
        let pids = changedApps
        changedApps = []
        guard standby == nil else { return }
        work(cause: "macos", trigger: "windows changed") {
            for pid in pids { carryOut(refresh(pid)) }
            carryOut(focusChange())
        }
        // A new window can be incomplete when macOS reports it.
        after(.milliseconds(300)) { manager in
            guard manager.standby == nil else { return }
            manager.work(cause: "macos", trigger: "windows changed") {
                for pid in pids { manager.carryOut(manager.refresh(pid)) }
                manager.settle()
            }
        }
    }

    /// Starts observing an app, or checks it again if it is known.
    private func add(_ info: AppInfo) {
        if apps[info.pid] == nil {
            let app = App(info: info)
            apps[info.pid] = app
            try? app.element.setTimeout(seconds: Self.callTimeout)
        }
        carryOut(refresh(info.pid))
    }

    /// Compares the windows of an app with the state.
    private func refresh(_ pid: pid_t) -> [Action] {
        guard let app = apps[pid] else { return [] }
        if app.observer == nil {
            app.observer = call("observe", app) {
                try AppObserver(pid: pid, app: app.element) { [weak self] in
                    self?.appChanged(pid)
                }
            }
        }
        guard let elements = call("windows", app, { try app.element.windows() }) else { return [] }
        let isHidden = call("hidden", app) { try app.element.isHidden() } ?? false
        let found = elements.compactMap { element in
            call("id", app) { try element.id() }.map { (id: $0, element: element) }
        }
        // The focused window goes last. When an app is hidden, the focus must not go to another
        // window of the same app, because that would show the app again.
        let listed =
            found.filter { $0.id != state.focused } + found.filter { $0.id == state.focused }
        let missing = Set(state.focusOrder.filter { tracked[$0]?.pid == pid })
            .subtracting(listed.map(\.id))
        let tabs = replacedTabs(listed.map(\.id), missing: missing)
        var actions: [Action] = []
        for (id, element) in listed {
            if tracked[id] == nil {
                guard let kind = call("kind", app, window: id, { try element.kind() }) ?? nil else {
                    continue
                }
                actions += open(id, element, kind, app, tabOf: tabs[id])
            }
            actions += updateVisibility(id, element, app, isHidden: isHidden, tabOf: tabs[id])
        }
        for id in missing { actions += checkMissing(id, app) }
        return actions
    }

    /// macOS lists only the front tab of a window, and each tab is a window with its own number.
    ///
    /// A window that appears exactly where another one disappeared is its next tab, so it takes
    /// the same workspace.
    private func replacedTabs(
        _ listed: [WindowID], missing: Set<WindowID>
    ) -> [WindowID: Workspace] {
        let gone = missing.filter { state.windows[$0]?.isSetAside == false }
        let new = listed.filter { state.windows[$0]?.isSetAside ?? true }
        guard !gone.isEmpty, !new.isEmpty else { return [:] }
        let frames = System.windowFrames()
        return new.reduce(into: [:]) { tabs, id in
            let former = gone.first { frames[$0] != nil && frames[$0] == frames[id] }
            tabs[id] = former.flatMap { state.windows[$0]?.workspace }
        }
    }

    private func open(
        _ id: WindowID, _ element: Element, _ kind: Element.Kind, _ app: App, tabOf tab: Workspace?
    ) -> [Action] {
        tracked[id] = Tracked(element: element, pid: app.info.pid)
        _ = call("observe", app, window: id) { try app.observer?.watch(window: element) }
        var known = tab
        if let saved = remembered.removeValue(forKey: id), saved.pid == app.info.pid {
            known = Workspace(saved.workspace)
            returnFrames[id] = saved.frame?.frame
        } else if known == nil, kind == .dialog {
            // A dialog belongs with the window that opened it.
            let parent = state.focusOrder.first { tracked[$0]?.pid == app.info.pid && $0 != id }
            known = parent.flatMap { state.windows[$0]?.workspace }
        }
        let actions = state.handle(
            .opened(id, appID: app.info.bundleID, in: known), rules: environment.settings.rules)
        if !actions.isEmpty { sentByRule[id] = clock.now + .seconds(2) }
        return actions
    }

    private func updateVisibility(
        _ id: WindowID, _ element: Element, _ app: App, isHidden: Bool, tabOf tab: Workspace?
    ) -> [Action] {
        guard let window = state.windows[id],
            let isMinimized = call("minimized", app, window: id, { try element.isMinimized() }),
            let isFullscreen = call("fullscreen", app, window: id, { try element.isFullscreen() })
        else { return [] }
        let event: Event
        if isFullscreen {
            event = .enteredFullscreen(id)
        } else if isMinimized || isHidden {
            guard !window.isSetAside else { return [] }
            event = .hidden(id)
            delayParkedFocus()
        } else {
            guard window.isSetAside else { return [] }
            event = .returned(id, in: tab)
        }
        return state.handle(event, rules: environment.settings.rules)
    }

    /// A window that the app no longer lists is closed, or in another Space.
    private func checkMissing(_ id: WindowID, _ app: App) -> [Action] {
        guard let element = tracked[id]?.element else { return [] }
        do {
            // This asks the app, so it fails when the window is gone.
            _ = try element.isMinimized()
            guard System.windowFrames()[id] != nil else {
                forget(id)
                return []
            }
            return state.handle(.enteredFullscreen(id), rules: environment.settings.rules)
        } catch  where error.code == .invalidUIElement {
            forget(id)
            return []
        } catch {
            // Forgetting a parked window would lose its frame, so any doubt keeps it.
            return []
        }
    }

    private func forget(_ id: WindowID) {
        tracked[id] = nil
        returnFrames[id] = nil
        sentByRule[id] = nil
        // macOS can now focus another window of the same app, in another workspace.
        delayParkedFocus()
        carryOut(state.handle(.closed(id), rules: environment.settings.rules))
    }

    /// Follows the keyboard, for example after a click in the Dock.
    private func focusChange(ignoringDelay: Bool = false) -> [Action] {
        guard let pid = environment.frontmost(), let app = apps[pid],
            let element = call("focused window", app, { try app.element.focusedWindow() }) ?? nil,
            let id = call("id", app, { try element.id() }), let window = state.windows[id],
            id != state.focused || !(state.isVisible(id) || window.isSetAside)
        else { return [] }
        let isParked = !state.isVisible(id) && !window.isSetAside
        if isParked, let end = sentByRule[id], clock.now < end {
            // The new window took the keyboard, but nobody can see it.
            after(end - clock.now) { $0.appChanged(pid) }
            if let focused = state.focused { return [.focus(focused)] }
            environment.leaveFocus()
            return []
        }
        if isParked, !ignoringDelay, let end = ignoresParkedFocusUntil, clock.now < end {
            after(end - clock.now) { $0.appChanged(pid) }
            return []
        }
        return state.handle(.focused(id), rules: environment.settings.rules)
    }

    private func delayParkedFocus() {
        ignoresParkedFocusUntil = clock.now + Self.focusDelay
    }

    // MARK: - Acting on windows

    private func carryOut(_ actions: [Action]) {
        guard !actions.isEmpty else { return }
        var leaving: [WindowID] = []
        for action in actions {
            switch action {
            case .restore(let id): restore(id)
            case .focus(let id): focus(id)
            case .park(let id): leaving.append(id)
            }
        }
        if !leaving.isEmpty, state.focused == nil {
            // Otherwise the keyboard stays in a window that nobody can see.
            delayParkedFocus()
            environment.leaveFocus()
        }
        park(leaving)
        // Apps can move a window back a moment later.
        after(.milliseconds(300)) { manager in
            guard manager.standby == nil else { return }
            manager.work(cause: "macos", trigger: "check") { manager.settle() }
        }
    }

    private func focus(_ id: WindowID) {
        guard let window = tracked[id], let app = apps[window.pid] else { return }
        delayParkedFocus()
        _ = call("main", app, window: id) { try window.element.makeMain() }
        _ = call("raise", app, window: id) { try window.element.raise() }
        _ = call("frontmost", app, window: id) { try app.element.makeFrontmost() }
    }

    private func restore(_ id: WindowID) {
        guard let saved = returnFrames[id], let window = tracked[id], let app = apps[window.pid]
        else { return }
        let displays = System.displays()
        let target = saved.reachable(on: displays)
        // The second try is for an app that ignored the first.
        for _ in 0..<2 {
            _ = call("move", app, window: id) { try window.element.move(to: target) }
            guard let actual = call("frame", app, window: id, { try window.element.frame() }) else {
                return
            }
            if actual.isAt(target) || actual.isReachable(on: displays) {
                returnFrames[id] = nil
                tracked[id]?.corrections = 0
                return
            }
        }
        tracked[id]?.corrections += 1
    }

    private func park(_ ids: [WindowID]) {
        let displays = System.displays()
        // A display can be missing for a moment, for example during sleep.
        guard !ids.isEmpty, !displays.isEmpty else { return }
        for id in ids where returnFrames[id] == nil {
            guard let window = tracked[id], let app = apps[window.pid] else { continue }
            returnFrames[id] = call("frame", app, window: id) { try window.element.frame() }?
                .reachable(on: displays)
        }
        // After this, a crash cannot lose a window.
        save()
        for id in ids {
            guard let window = tracked[id], let app = apps[window.pid],
                let spot = parkingSpot(id, on: displays)
            else { continue }
            _ = call("move", app, window: id) { try window.element.move(to: spot) }
        }
    }

    private func parkingSpot(_ id: WindowID, on displays: [Frame]) -> Frame? {
        // Zoom moves its window back when one point stays visible (AeroSpace issue 527).
        let sliver = state.windows[id]?.appID == "us.zoom.xos" ? 0.0 : 1.0
        return returnFrames[id]?.parked(on: displays, sliver: sliver)
    }

    /// Compares every window with where it must be, and corrects it at most twice.
    private func settle() {
        for id in misplaced() {
            guard let window = tracked[id], window.corrections < 2, let app = apps[window.pid],
                !isPaused(app)
            else { continue }
            if state.isVisible(id) {
                if returnFrames[id] == nil {
                    returnFrames[id] = call("frame", app, window: id) {
                        try window.element.frame()
                    }
                }
                restore(id)
            } else {
                tracked[id]?.corrections += 1
                park([id])
            }
        }
        let wrong = Set(misplaced())
        for id in tracked.keys where !wrong.contains(id) { tracked[id]?.corrections = 0 }
    }

    /// The windows that are not where the state says.
    private func misplaced() -> [WindowID] {
        let displays = System.displays()
        guard !displays.isEmpty else { return [] }
        let actual = System.windowFrames()
        return state.focusOrder.filter { id in
            guard let window = state.windows[id], !window.isSetAside, let frame = actual[id] else {
                return false
            }
            if window.workspace == state.active {
                return returnFrames[id] != nil || !frame.isReachable(on: displays)
            }
            // macOS keeps the height of the title bar on screen, so the exact spot varies.
            return returnFrames[id] == nil || frame.isReachable(on: displays)
        }
    }

    private func restoreEverything() {
        for id in returnFrames.keys {
            alarm(Self.workLimit)
            restore(id)
        }
    }

    // MARK: - Calls and work

    /// Makes one call to an app, unless the app is paused. Records its result and duration.
    private func call<T>(
        _ name: String, _ app: App, window: WindowID? = nil,
        _ body: () throws -> T
    ) -> T? {
        if let end = app.pausedUntil {
            guard clock.now >= end else { return nil }
            app.pausedUntil = nil
        }
        let start = clock.now
        var result = "ok"
        defer {
            calls.append(
                CallRecord(
                    call: name, window: window?.rawValue, pid: app.info.pid, result: result,
                    ms: (clock.now - start).milliseconds))
        }
        do {
            let value = try body()
            if app.pause != .zero {
                // The app answers again, so its windows get new chances.
                for id in tracked.keys where tracked[id]?.pid == app.info.pid {
                    tracked[id]?.corrections = 0
                }
            }
            app.pause = .zero
            app.isDenied = false
            return value
        } catch {
            let failure = error as? AccessibilityError ?? AccessibilityError(code: .failure)
            result = failure.name
            switch failure.code {
            case .cannotComplete: pause(app)
            case .apiDisabled: app.isDenied = true
            default: break
            }
            return nil
        }
    }

    /// Leaves an app alone for a while, longer each time.
    private func pause(_ app: App) {
        app.pause = min(max(.seconds(1), app.pause * 2), .seconds(30))
        app.pausedUntil = clock.now + app.pause
        let pid = app.info.pid
        after(app.pause) { $0.appChanged(pid) }
    }

    private func work(cause: String, trigger: String, _ body: () -> Void) {
        work(cause: cause, trigger: trigger, isCommand: false) {
            body()
            return "ok"
        }
    }

    /// Runs one piece of work. macOS ends the program if the work never finishes, and `launchd`
    /// starts it again.
    private func work(
        cause: String, trigger: String, isCommand: Bool, _ body: () -> String
    ) {
        guard !isWorking else {
            _ = body()
            return
        }
        isWorking = true
        calls = []
        let before = state
        let parkedBefore = Set(returnFrames.keys)
        let start = clock.now
        alarm(Self.workLimit)
        let result = body()
        alarm(0)
        isWorking = false
        let changed = state != before || parkedBefore != Set(returnFrames.keys)
        if changed { save() }
        let failed = calls.contains { $0.result != "ok" }
        if changed || isCommand || failed {
            record(
                cause: cause, trigger: trigger, result: result,
                ms: (clock.now - start).milliseconds, parkedBefore: parkedBefore)
        }
        onChange()
        if apps.values.contains(where: \.isDenied), !environment.isTrusted() { evaluate() }
    }

    private func record(
        cause: String, trigger: String, result: String, ms: Double, parkedBefore: Set<WindowID>
    ) {
        let parked = Set(returnFrames.keys)
        let actions =
            parked.subtracting(parkedBefore).map { "park \($0.rawValue)" }.sorted()
            + parkedBefore.subtracting(parked).map { "restore \($0.rawValue)" }.sorted()
        let entry = Entry(
            seq: journal.nextNumber, time: .now, cause: cause, trigger: trigger, result: result,
            ms: ms, active: state.active.name, previous: state.previous?.name,
            focused: state.focused?.rawValue, actions: actions, calls: calls)
        journal.append(entry)
        onEntry(entry)
    }

    private func isPaused(_ app: App) -> Bool {
        guard let end = app.pausedUntil else { return false }
        return end > clock.now
    }

    private func after(_ delay: Duration, _ body: @escaping (Manager) -> Void) {
        let deadline = DispatchTime.now() + .milliseconds(Int(delay.milliseconds.rounded(.up)))
        DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self)
            }
        }
    }

    private func save() {
        guard standby == nil || standby == .repeatedCrashes else { return }
        let windows = state.focusOrder.compactMap { id -> SavedState.SavedWindow? in
            guard let window = state.windows[id], let pid = tracked[id]?.pid else { return nil }
            return SavedState.SavedWindow(
                id: id.rawValue, pid: pid, workspace: window.workspace.name,
                frame: returnFrames[id].map(WindowFrame.init))
        }
        write(
            SavedState(
                bootTime: Storage.bootTime, active: state.active.name,
                previous: state.previous?.name, windows: windows + remembered.values,
                unfinishedStarts: unfinishedStarts))
    }

    private func write(_ saved: SavedState) {
        do {
            try environment.storage.save(saved)
        } catch {
            Log.error("cannot save the state: \(error)")
        }
    }

    // MARK: - Reports

    /// Everything a client can know about the windows.
    func report() -> StateReport {
        let actual = System.windowFrames()
        let windows = state.focusOrder.compactMap { id -> StateReport.WindowReport? in
            guard let window = state.windows[id], let item = tracked[id], let app = apps[item.pid]
            else { return nil }
            let frame = returnFrames[id] ?? actual[id]
            return StateReport.WindowReport(
                id: id.rawValue, appId: window.appID, app: app.info.name,
                title: call("title", app, window: id) { try item.element.title() } ?? "",
                pid: item.pid, workspace: window.workspace.name, focused: state.focused == id,
                parked: returnFrames[id] != nil, setAside: window.isSetAside,
                frame: frame.map(WindowFrame.init))
        }
        return StateReport(
            active: state.active.name, previous: state.previous?.name,
            focused: state.focused?.rawValue,
            workspaces: Set(windows.map(\.workspace) + [state.active.name]).sorted(),
            windows: windows)
    }

    /// What is wrong, and how to fix it.
    func diagnose() -> Diagnosis {
        var problems: [Diagnosis.Problem] = []
        switch standby {
        case .noPermission: problems.append(.noPermission)
        case .otherManager(let name): problems.append(.otherManager(name))
        case .repeatedCrashes: problems.append(.repeatedCrashes)
        case nil: break
        }
        if let holder = System.secureInputHolder() { problems.append(.secureInput(holder)) }
        if let failed = shortcuts?.failed, !failed.isEmpty {
            problems.append(.shortcutsRefused(failed.map(\.name)))
        }
        let denied = apps.values.filter(\.isDenied).map(\.info.name).sorted()
        if !denied.isEmpty { problems.append(.appsNotAllowed(denied)) }
        let silent = apps.values.filter(isPaused).map(\.info.name).sorted()
        if !silent.isEmpty { problems.append(.appsNotAnswering(silent)) }
        if standby == nil {
            let wrong = misplaced()
            if !wrong.isEmpty { problems.append(.windowsMisplaced(wrong.map(\.rawValue))) }
        }
        return Diagnosis(
            ok: problems.isEmpty, status: standby == nil ? "managing" : "standby",
            problems: problems, windows: state.windows.count, lastCrash: lastCrash)
    }
}

extension Duration {
    /// The duration in milliseconds, with two decimals.
    var milliseconds: Double {
        let (seconds, attoseconds) = components
        let value = Double(seconds) * 1_000 + Double(attoseconds) / 1e15
        return (value * 100).rounded() / 100
    }
}

import AppKit
import CajonCore
import CajonProtocol

/// Why a change of the settings was refused.
enum ChangeError: String, Error, CaseIterable {
    case shortcutRefused = "shortcut_refused"
    case notSaved = "not_saved"
}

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
        /// What applies until a client changes something.
        var settings: Settings
        var applications: () -> [AppInfo]
        var frontmost: () -> pid_t?
        var isTrusted: () -> Bool
        var otherManager: () -> String?
        var isLocked: () -> Bool
        var keyboardLayout: () -> String?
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
        /// How long the calls of the current switch took.
        var spent = Duration.zero
        /// The current switch continued without the rest of its windows.
        var isOverLimit = false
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
    /// What one app can take of a switch. The slowest one took 119 ms in 538 switches on an M4.
    private static let switchLimit = Duration.milliseconds(500)
    /// How long macOS can still report the old focus after a change.
    private static let focusDelay = Duration.milliseconds(400)

    private let environment: Environment
    private let clock = ContinuousClock()
    let journal: Journal
    private(set) var state: State
    /// What applies now.
    private(set) var settings: Settings
    /// What the file of the person says, without the changes that are not saved.
    private var savedSettings: Settings
    /// The file when it was last read or written. `nil` when there was none.
    private var settingsContent: Data?
    private(set) var standby: Standby? = .noPermission
    private(set) var lastCrash: Date?
    private var unfinishedStarts: [Date] = []
    private var apps: [pid_t: App] = [:]
    private var tracked: [WindowID: Tracked] = [:]
    private var parked: Set<WindowID> = []
    /// Where windows were with these displays and with others.
    private var places = Places()
    /// The displays for which macOS has finished placing the windows.
    private var settledLayout: Layout?
    /// Windows that may not be on the display of their workspace yet, or not in the right size.
    ///
    /// Any other visible window on a different display was dragged there by a person.
    private var unplaced: Set<WindowID> = []
    /// Apps can still move their windows until then, because the displays changed.
    private var placingUntil: ContinuousClock.Instant?
    /// macOS reported a display change, and no check has followed yet.
    private var isLayoutReported = false
    /// Workspaces from the last run, until each window is found.
    private var remembered: [WindowID: SavedState.SavedWindow] = [:]
    private var shortcuts: ShortcutListener?
    private var changedApps: Set<pid_t> = []
    /// Windows that a rule sent away a moment ago. Their focus must not switch the workspace.
    private var sentByRule: [WindowID: ContinuousClock.Instant] = [:]
    private var ignoresParkedFocusUntil: ContinuousClock.Instant?
    /// An earlier run may have left windows parked, and nothing has returned them yet.
    private var needsRecovery = true
    /// While it reads which windows exist, it moves none.
    private var isReading = false
    /// While it carries out a switch, a slow app cannot hold up the others.
    private var isSwitching = false
    /// The file of someone else that has the settings, such as a Nix module.
    private var declaredFile: URL?
    /// Another program to use as `init`.
    private var declaredInit: URL?
    private var hasStartedInit = false
    let programs = Programs()
    private let started = Date.now
    /// What is wrong with the settings file, since someone last tried to reload it.
    private var settingsMistake: String?
    /// The last save failed, for example because the disk is full.
    private(set) var cannotSave = false
    /// What the current piece of work wrote to the file.
    private var written: SavedState?
    private var calls: [CallRecord] = []
    /// What the current piece of work did, beside parking and restoring.
    private var moves: [String] = []
    /// The windows that a client already knows, to report the new ones and the closed ones.
    private var knownWindows: Set<WindowID> = []
    private var isWorking = false

    /// Called after each piece of work that did something.
    var onEntry: (Entry) -> Void = { _ in }
    /// Called when the active workspace or the status can have changed.
    var onChange: () -> Void = {}

    init(environment: Environment) {
        self.environment = environment
        var settings = environment.settings
        do {
            if let data = try environment.storage.readSettings() {
                settings = try SettingsFile.read(data, over: environment.settings)
                settingsContent = data
            }
        } catch {
            settingsMistake = SettingsFile.explanation(of: error)
        }
        self.settings = settings
        savedSettings = settings
        state = State(active: settings.initialWorkspace)
        journal = Journal(file: environment.storage.journal)
        do {
            try Element.setTimeout(seconds: Self.callTimeout)
        } catch {
            Log.error("cannot limit the calls to apps: \(error.name)")
        }
        programs.onEnd = { [weak self] name, failure in
            guard failure != nil else { return }
            self?.work(cause: "manager", trigger: "\(name) ended", isReported: true) {
                Diagnosis.Problem.Code.programFailed.rawValue
            }
        }
    }

    /// Uses a file that belongs to someone else. A change of a client then ends with this run.
    func declare(_ file: URL) throws {
        settings = try SettingsFile.read(Data(contentsOf: file), over: environment.settings)
        settingsMistake = nil
        declaredFile = file
    }

    /// Uses another program as `init`.
    func declareInit(_ file: URL) { declaredInit = file }

    /// Starts `init`, after it stops the one from before.
    private func startInit() {
        hasStartedInit = true
        programs.startInit(declaredInit ?? environment.storage.initFile)
    }

    /// The file with the settings, also when it does not exist yet.
    private var settingsFile: URL { declaredFile ?? environment.storage.settingsFile }

    /// Why a change does not go to the file. `nil` when it does.
    private func unsaved(isFromInit: Bool = false) -> SettingsReport.Unsaved? {
        if isFromInit { return .`init` }
        if declaredFile != nil { return .declared }
        guard let current = try? environment.storage.readSettings() else {
            // Nobody can read it, or it is missing. Then only an earlier one would be lost.
            let exists = FileManager.default.fileExists(atPath: settingsFile.path)
            return exists ? .readOnly : settingsContent == nil ? nil : .edited
        }
        guard current == settingsContent else { return .edited }
        guard SettingsFile.isPlain(current) else { return .comments }
        return environment.storage.canWriteSettings ? nil : .readOnly
    }

    func settingsReport(unsaved: SettingsReport.Unsaved?) -> SettingsReport {
        SettingsReport(settings, unsaved: unsaved, file: settingsFile.path)
    }

    func settingsReport() -> SettingsReport { settingsReport(unsaved: unsaved()) }

    /// The file with the settings. Without one, it writes an empty one first.
    func settingsFileToEdit() throws -> URL {
        if let declaredFile { return declaredFile }
        let file = environment.storage.settingsFile
        if !FileManager.default.fileExists(atPath: file.path) {
            try write(environment.settings)
        }
        return file
    }

    private func write(_ settings: Settings) throws {
        // An editor can have saved the file since the last check.
        guard try environment.storage.readSettings() == settingsContent else {
            throw CocoaError(.fileWriteFileExists)
        }
        let data = Data(SettingsFile.text(settings, over: environment.settings).utf8)
        try environment.storage.writeSettings(data)
        settingsContent = data
        savedSettings = settings
    }

    /// Reads the settings file again, and starts `init` again. With a mistake in the file, the old
    /// settings stay.
    ///
    /// `init` itself can ask for this. It must not start again then, because that never ends.
    func reload(cause: String, trigger: String, isFromInit: Bool = false) throws {
        var failure: (any Error)?
        work(cause: cause, trigger: trigger, isReported: true) {
            do {
                if let declaredFile {
                    settings = try SettingsFile.read(
                        Data(contentsOf: declaredFile), over: environment.settings)
                } else {
                    let data = try environment.storage.readSettings()
                    settings =
                        try data.map { try SettingsFile.read($0, over: environment.settings) }
                        ?? environment.settings
                    savedSettings = settings
                    settingsContent = data
                }
                settingsMistake = nil
                listen()
                return "ok"
            } catch {
                settingsMistake = SettingsFile.explanation(of: error)
                failure = error
                return Refusal.Reason.invalidSettings.rawValue
            }
        }
        if let failure { throw failure }
        guard !isFromInit else { return }
        programs.forgetFailures()
        // In standby, it starts when the manager does.
        if standby == nil {
            startInit()
        } else {
            programs.stopInit()
            hasStartedInit = false
        }
        onChange()
    }

    // MARK: - Starting and stopping

    func start(now: Date = .now) {
        let saved = environment.storage.load()
        unfinishedStarts = (saved?.unfinishedStarts ?? []).filter {
            now.timeIntervalSince($0) < 60
        }
        lastCrash = saved?.unfinishedStarts.last
        if unfinishedStarts.count >= 3 { standby = .repeatedCrashes }
        unfinishedStarts.append(now)
        // Count this start before any app can stop it.
        updateSavedStarts(unfinishedStarts)
        evaluate()
        if standby == nil { save() }
        after(.seconds(60)) { manager in
            guard manager.standby != .repeatedCrashes else { return }
            manager.unfinishedStarts = [now]
            manager.save()
        }
    }

    /// Starts or stops managing when the permission or another manager changes.
    ///
    /// Without `lookingForOtherManager`, a manager that manages windows leaves other managers
    /// alone. One in standby still looks before it starts, but one that stopped after crashes
    /// never starts again, so only a full look checks for another manager.
    func evaluate(lookingForOtherManager: Bool = true) {
        guard environment.isTrusted() else {
            if standby != .repeatedCrashes { standDown(.noPermission) }
            return
        }
        let other: String? =
            if lookingForOtherManager || (standby != nil && standby != .repeatedCrashes) {
                environment.otherManager()
            } else {
                nil
            }
        if standby != nil, standby == .repeatedCrashes || other != nil { recover() }
        guard standby != .repeatedCrashes else { return }
        if let other {
            if standby == nil {
                work(cause: "manager", trigger: "another manager started") { restoreEverything() }
            }
            standDown(.otherManager(other))
        } else if standby != nil {
            standby = nil
            work(cause: "manager", trigger: "start") {
                manage(from: environment.storage.load())
            }
            if !hasStartedInit { startInit() }
        }
    }

    /// Returns the windows that an earlier run left parked, without managing them.
    private func recover() {
        guard needsRecovery, canSeeWindows else { return }
        needsRecovery = false
        guard let saved = environment.storage.load(), saved.windows.contains(where: \.parked) else {
            return
        }
        let reason = standby
        work(cause: "manager", trigger: "recovery") {
            readWindows(from: saved)
            restoreEverything()
            save()
        }
        standby = reason
        letGo()
        onChange()
    }

    /// Restores every window. The caller ends the program.
    func stop() {
        programs.stopInit()
        // The program ends before the time that `init` has to end by itself.
        defer { programs.killInit() }
        guard standby == nil else {
            updateSavedStarts([])
            return
        }
        work(cause: "manager", trigger: "quit") { restoreEverything() }
        unfinishedStarts = []
        save()
        letGo()
    }

    /// Forgets the windows, so that a check from before cannot move them any more.
    private func letGo() {
        shortcuts = nil
        apps = [:]
        tracked = [:]
        parked = []
        places = Places()
        settledLayout = nil
        unplaced = []
        placingUntil = nil
        isLayoutReported = false
    }

    /// Changes only the starts, so the frames stay for the next run.
    private func updateSavedStarts(_ starts: [Date]) {
        var saved =
            environment.storage.load()
            ?? SavedState(
                bootSession: Storage.bootSession, active: state.active.name, previous: nil,
                main: nil,
                windows: [], places: [], unfinishedStarts: [])
        saved.unfinishedStarts = starts
        _ = write(saved)
    }

    private func manage(from saved: SavedState?) {
        // Behind the lock screen it finds no window, so the parked ones still need it.
        needsRecovery = !canSeeWindows
        readWindows(from: saved)
        // Show the workspace of the window in use before parking anything.
        _ = focusChange(ignoringDelay: true)
        settle()
        checkSoon()
        listen()
    }

    /// Finds every window and the workspace it had, and moves none.
    private func readWindows(from saved: SavedState?) {
        standby = nil
        isReading = true
        defer { isReading = false }
        // Window numbers start again after a reboot.
        let saved = saved?.bootSession == Storage.bootSession ? saved : nil
        let layout = System.layout()
        state = State(
            active: saved.flatMap { Workspace($0.active) } ?? settings.initialWorkspace,
            previous: saved?.previous.flatMap { Workspace($0) },
            main: saved?.main.flatMap { Workspace($0) }, displays: layout.displays.count)
        remembered = (saved?.windows ?? []).reduce(into: [:]) { windows, window in
            windows[WindowID(rawValue: window.id)] = window
        }
        places = saved?.savedPlaces ?? Places()
        settledLayout = layout
        // The displays changed while nothing managed the windows.
        let isChanged = places.layouts.first.map { $0.layout != layout } ?? false
        unplaced = Set(remembered.filter { isChanged || $0.value.unplaced == true }.keys)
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
        // These are not new.
        knownWindows = Set(state.windows.keys)
    }

    /// Registers the shortcuts of the settings.
    private func listen() {
        guard standby == nil else { return }
        // macOS refuses a shortcut that the old listener still holds.
        shortcuts = nil
        let table = settings.shortcuts.sorted { $0.key.name < $1.key.name }
        shortcuts = ShortcutListener(table: table.map { ($0.key, $0.value) }) {
            [weak self] shortcut, binding in
            self?.pressed(shortcut, binding)
        }
    }

    private func standDown(_ reason: Standby) {
        guard standby != reason else { return }
        // Without the permission, the parked windows had to stay where they are.
        if !parked.isEmpty { needsRecovery = true }
        standby = reason
        letGo()
        onChange()
    }

    // MARK: - Commands

    private func pressed(_ shortcut: Shortcut, _ binding: Binding) {
        switch binding {
        case .command(let command):
            _ = try? perform(command, cause: "shortcut", trigger: shortcut.name)
        case .program(let line):
            work(cause: "shortcut", trigger: shortcut.name, isReported: true) {
                programs.run(line, for: shortcut.name)
                    ? "ok" : Diagnosis.Problem.Code.programFailed.rawValue
            }
        }
    }

    /// Carries out a command and reports it in the journal.
    func perform(_ command: Command, cause: String, trigger: String) throws(CommandError) {
        var failure: CommandError?
        work(cause: cause, trigger: trigger, isReported: true) {
            do throws(CommandError) {
                // Otherwise it would take the last window, while the person is on the desktop.
                if case .send(_, nil) = command {
                    if isKeyboardOnDesktop { throw .noFocusedWindow }
                    // The person can have chosen another window that macOS has not reported yet.
                    carryOut(focusChange())
                }
                carryOut(try state.perform(command))
                // A minimized window goes to its display when it returns.
                if case .send(_, let id?) = command, state.windows[id]?.isSetAside == true {
                    unplaced.insert(id)
                }
                return "ok"
            } catch {
                failure = error
                return error.rawValue
            }
        }
        if let failure { throw failure }
    }

    /// Changes a rule or a shortcut, now and for the next runs. It returns why the change does not
    /// stay, if it does not. This also works in standby.
    @discardableResult
    func change(
        _ change: Change, trigger: String, isFromInit: Bool = false
    ) throws(ChangeError) -> SettingsReport.Unsaved? {
        var failure: ChangeError?
        let unsaved = unsaved(isFromInit: isFromInit)
        work(cause: "client", trigger: trigger, isReported: true) {
            let before = settings
            settings.apply(change)
            failure = applyChange(change, isSaved: unsaved == nil)
            guard let failure else { return "ok" }
            settings = before
            listen()
            return failure.rawValue
        }
        if let failure { throw failure }
        return unsaved
    }

    private func applyChange(_ change: Change, isSaved: Bool) -> ChangeError? {
        if case .shortcut(let shortcut, _) = change {
            listen()
            if shortcuts?.failed.contains(shortcut) == true { return .shortcutRefused }
        }
        guard isSaved else { return nil }
        do {
            // Without the changes that must not stay, such as the ones of `init`.
            var next = savedSettings
            next.apply(change)
            try write(next)
            return nil
        } catch {
            Log.error("cannot save the settings: \(error)")
            return .notSaved
        }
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
        guard standby == nil, canSeeWindows else { return }
        let layout = System.layout()
        let isChanged = layout != settledLayout || isLayoutReported
        // The second check comes 3 seconds after this one.
        if isChanged { distrustPlaces(for: .milliseconds(2_500)) }
        isLayoutReported = false
        // A display change is worth a line in the journal, also when no window moves.
        work(cause: "macos", trigger: trigger, isReported: isChanged) {
            // macOS moved the windows, so earlier corrections say nothing about the apps.
            for id in tracked.keys { tracked[id]?.corrections = 0 }
            // First, because a new window can be on a new display.
            carryOut(state.handle(.displaysChanged(layout.displays.count), rules: settings.rules))
            for info in environment.applications() {
                alarm(Self.workLimit)
                add(info)
            }
            carryOut(focusChange())
            settle()
            settledLayout = layout
            // After a start behind the lock screen, an app can still be missing or not answer. Its
            // parked windows would have nobody to return them if another manager started now.
            needsRecovery = needsRecovery && remembered.values.contains(where: \.parked)
            return "ok"
        }
    }

    /// macOS reported another layout, and has already moved windows. The check comes later.
    ///
    /// A display can also be back before the check, and then only this report shows it.
    func displaysChanged() {
        guard standby == nil else { return }
        isLayoutReported = true
        distrustPlaces(for: .seconds(2))
    }

    /// Until then, a window on another display was moved by macOS and not by a person.
    private func distrustPlaces(for duration: Duration) {
        unplaced = Set(tracked.keys)
        placingUntil = clock.now + duration
    }

    /// Notes what a person did with the mouse, which macOS does not report. Returns `false` when it
    /// could not look, and then it does not call `onChange`.
    @discardableResult
    func noteWindows() -> Bool {
        guard standby == nil, canSeeWindows else { return false }
        work(cause: "macos", trigger: "windows changed", isReported: false, onlyLooks: true) {
            "ok"
        }
        return true
    }

    /// Behind the lock screen, or with every display off, macOS does not say which windows exist.
    private var canSeeWindows: Bool {
        !environment.isLocked() && !System.layout().displays.isEmpty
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
        }
        carryOut(refresh(info.pid))
    }

    /// Compares the windows of an app with the state.
    private func refresh(_ pid: pid_t) -> [Action] {
        guard canSeeWindows, let app = apps[pid] else { return [] }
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
        // The app stopped answering on the way, so the list says nothing about the rest.
        guard !isPaused(app) else { return [] }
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
        let frames = System.windowFrames(of: gone.union(new))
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
            if saved.parked { parked.insert(id) }
        } else if known == nil, kind == .dialog {
            // A dialog belongs with the window that opened it.
            let parent = state.focusOrder.first { tracked[$0]?.pid == app.info.pid && $0 != id }
            known = parent.flatMap { state.windows[$0]?.workspace }
        }
        let layout = System.layout()
        let frame = layout.displays.count > 1 ? frame(of: id, element, app) : nil
        let actions = state.handle(
            .opened(
                id, appID: app.info.bundleID, in: known,
                on: frame.flatMap { layout.display(under: $0) }), rules: settings.rules)
        if !state.isVisible(id) { sentByRule[id] = clock.now + .seconds(2) }
        // While cajon starts, nothing moves yet. A window with a workspace from the last run stays
        // on its display, because only a person can have put it there.
        if known == nil, actions.contains(.move(id)) { unplaced.insert(id) }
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
        return state.handle(event, rules: settings.rules)
    }

    /// A window that the app no longer lists is closed, or in another Space.
    private func checkMissing(_ id: WindowID, _ app: App) -> [Action] {
        guard let element = tracked[id]?.element, !isPaused(app) else { return [] }
        do {
            // This asks the app, so it fails when the window is gone.
            _ = try element.isMinimized()
            guard System.windowFrames(of: [id])[id] != nil else {
                forget(id)
                return []
            }
            return state.handle(.enteredFullscreen(id), rules: settings.rules)
        } catch  where error.code == .invalidUIElement {
            forget(id)
            return []
        } catch {
            // Forgetting a parked window would lose its frame, so any doubt keeps it.
            if error.code == .cannotComplete { pause(app) }
            return []
        }
    }

    private func forget(_ id: WindowID) {
        tracked[id] = nil
        parked.remove(id)
        unplaced.remove(id)
        places.forget(id)
        sentByRule[id] = nil
        // macOS can now focus another window of the same app, in another workspace.
        delayParkedFocus()
        carryOut(state.handle(.closed(id), rules: settings.rules))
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
        // A window on another display can also have had the keyboard before the change.
        let isAway = window.workspace != state.active && !window.isSetAside
        if isAway, !ignoringDelay, let end = ignoresParkedFocusUntil, clock.now < end {
            after(end - clock.now) { $0.appChanged(pid) }
            return []
        }
        return state.handle(.focused(id), rules: settings.rules)
    }

    /// Whether the app in front has no window with the keyboard, such as Finder on the desktop.
    private var isKeyboardOnDesktop: Bool {
        guard let pid = environment.frontmost(), let app = apps[pid],
            let window = call("focused window", app, { try app.element.focusedWindow() })
        else { return false }
        return window == nil
    }

    /// Finds the windows that a person dragged to another display.
    private func followDrags() {
        let layout = System.layout()
        guard standby == nil, !isReading, layout.displays.count > 1, layout == settledLayout,
            !isPlacing
        else { return }
        let actual = System.windowFrames(of: state.focusOrder)
        for id in state.focusOrder
        where state.isVisible(id) && !parked.contains(id) && !unplaced.contains(id) {
            guard let display = actual[id].flatMap({ layout.display(under: $0) }),
                let window = state.windows[id], display != state.display(of: window.workspace),
                // The app knows its frame at once, and the window server a moment later.
                let item = tracked[id], let app = apps[item.pid],
                let frame = frame(of: id, item.element, app),
                layout.display(under: frame) == display
            else { continue }
            _ = state.handle(.dragged(id, to: display), rules: settings.rules)
            if let workspace = state.windows[id]?.workspace {
                moves.append("assign \(id.rawValue) \(workspace.name)")
            }
        }
    }

    private var isPlacing: Bool { placingUntil.map { clock.now < $0 } ?? false }

    private func delayParkedFocus() {
        ignoresParkedFocusUntil = clock.now + Self.focusDelay
    }

    // MARK: - Acting on windows

    private func carryOut(_ actions: [Action]) {
        guard !actions.isEmpty, !isReading else { return }
        isSwitching = true
        defer {
            isSwitching = false
            for app in apps.values where app.isOverLimit {
                app.isOverLimit = false
                pause(app)
            }
        }
        var leaving: [WindowID] = []
        var moving: [WindowID] = []
        var isKeyboardSafe = state.focused != nil
        var isKeyboardReleased = false
        for action in actions {
            switch action {
            case .restore(let id): restore(id)
            case .focus(let id): isKeyboardSafe = focus(id)
            case .park(let id):
                // It can be minimized or in fullscreen by now.
                if state.windows[id]?.isSetAside == false { leaving.append(id) }
            case .move(let id): moving.append(id)
            case .releaseKeyboard: isKeyboardReleased = true
            }
        }
        for id in moving {
            unplaced.insert(id)
            show(id)
        }
        if isKeyboardReleased || !leaving.isEmpty && !isKeyboardSafe {
            // Otherwise the keyboard stays in a window that nobody can see.
            delayParkedFocus()
            environment.leaveFocus()
        }
        park(leaving)
        checkSoon()
    }

    /// Apps can move a window back a moment later.
    private func checkSoon() {
        after(.milliseconds(300)) { manager in
            guard manager.standby == nil else { return }
            manager.work(cause: "macos", trigger: "check") { manager.settle() }
        }
    }

    /// Returns `false` when the keyboard may still be somewhere else.
    private func focus(_ id: WindowID) -> Bool {
        guard let window = tracked[id], let app = apps[window.pid] else { return false }
        delayParkedFocus()
        // A slow app gets the keyboard anyway, because nothing gives it later.
        let isLimited = isSwitching
        isSwitching = false
        defer { isSwitching = isLimited }
        _ = call("main", app, window: id) { try window.element.makeMain() }
        _ = call("raise", app, window: id) { try window.element.raise() }
        return call("frontmost", app, window: id) { try app.element.makeFrontmost() } != nil
    }

    /// Moves a window that is on screen to its place, as if it had been parked.
    private func show(_ id: WindowID) {
        let wasParked = !parked.insert(id).inserted
        restore(id)
        if !parked.contains(id) {
            moves.append("move \(id.rawValue)")
        } else if !wasParked {
            // The app refused, so the window is still on screen where it was.
            parked.remove(id)
        }
    }

    private func frame(of id: WindowID, _ element: Element, _ app: App) -> Frame? {
        call("frame", app, window: id) { try element.frame() }
    }

    /// The display of the workspace of a window, by its place in the layout.
    private func display(of id: WindowID) -> Int {
        state.windows[id].map { state.display(of: $0.workspace) } ?? 0
    }

    private func destination(of id: WindowID, in layout: Layout) -> Frame? {
        places.destination(of: id, in: layout, display: display(of: id))
    }

    private func restore(_ id: WindowID) {
        let layout = System.layout()
        guard parked.contains(id), let window = tracked[id], let app = apps[window.pid],
            // Without a record, a place near this one is better than none.
            let target = destination(of: id, in: layout)
                ?? frame(of: id, window.element, app).map({
                    layout.translate($0, to: layout, display: self.display(of: id))
                })
        else { return }
        let display = layout.display(under: target)
        // Its last place was on another display, so the size can be a different one.
        if places.frame(of: id, in: layout).map({ layout.display(under: $0) != display }) ?? true {
            unplaced.insert(id)
        }
        // The second try is for an app that ignored the first.
        for _ in 0..<2 {
            if unplaced.contains(id) {
                _ = call("place", app, window: id) { try window.element.place(at: target) }
            } else {
                _ = call("move", app, window: id) { try window.element.move(to: target) }
            }
            guard let actual = frame(of: id, window.element, app) else { return }
            if actual.isAt(target) || display != nil && layout.display(under: actual) == display {
                parked.remove(id)
                tracked[id]?.corrections = 0
                return
            }
        }
        tracked[id]?.corrections += 1
    }

    private func park(_ ids: [WindowID]) {
        let layout = System.layout()
        // A display can be missing for a moment, for example during sleep.
        guard !ids.isEmpty, !layout.displays.isEmpty else { return }
        let actual = System.windowFrames(of: ids)
        var new: [WindowID] = []
        for id in ids where !parked.contains(id) {
            guard let window = tracked[id], let app = apps[window.pid] else { continue }
            // Right after a display change, the older place is better than where macOS put it.
            let isKnown = destination(of: id, in: layout) != nil
            if !isKnown || layout == settledLayout && !unplaced.contains(id) {
                // The window server answers at once, also for a slow app. Right after a window
                // returns, it can still show the corner, and then the record is newer.
                if let frame = actual[id], frame.isReachable(on: layout.frames) {
                    places.remember([id: frame], in: layout)
                } else if !isKnown {
                    guard let frame = frame(of: id, window.element, app) else { continue }
                    places.remember([id: frame.reachable(on: layout.frames)], in: layout)
                }
            }
            parked.insert(id)
            new.append(id)
        }
        // After this, a crash cannot lose a window. Without it, the windows stay on screen.
        guard save() else {
            parked.subtract(new)
            return
        }
        for id in ids {
            guard let window = tracked[id], let app = apps[window.pid],
                let spot = parkingSpot(id, in: layout)
            else { continue }
            _ = call("move", app, window: id) { try window.element.move(to: spot) }
        }
    }

    private func parkingSpot(_ id: WindowID, in layout: Layout) -> Frame? {
        guard parked.contains(id) else { return nil }
        // Zoom moves its window back when one point stays visible (AeroSpace issue 527).
        let sliver = state.windows[id]?.appID == "us.zoom.xos" ? 0.0 : 1.0
        return destination(of: id, in: layout)?.parked(on: layout.frames, sliver: sliver)
    }

    /// What macOS still shows of the parked windows.
    func parkedStrips() -> [Frame] {
        guard standby == nil, !parked.isEmpty else { return [] }
        let actual = System.windowFrames(of: parked)
        return Frame.strips(of: parked.compactMap { actual[$0] }, on: System.layout().frames)
    }

    /// Compares every window with where it must be, and corrects it at most twice.
    private func settle() {
        let layout = System.layout()
        for id in misplaced(in: layout) {
            guard let window = tracked[id], window.corrections < 2, let app = apps[window.pid],
                !isPaused(app)
            else { continue }
            if state.isVisible(id) {
                let isMoved = unplaced.contains(id)
                show(id)
                // An app that refuses the size answers every time, so each try counts.
                if isMoved { tracked[id]?.corrections = window.corrections + 1 }
            } else {
                tracked[id]?.corrections += 1
                park([id])
            }
        }
        let wrong = Set(misplaced(in: layout))
        for id in tracked.keys where !wrong.contains(id) { tracked[id]?.corrections = 0 }
        guard !isPlacing else { return }
        // A window that cannot go to its display stays where it is, with the workspace there.
        unplaced = unplaced.filter { id in
            guard let window = tracked[id] else { return false }
            // A parked window gets its size only when it returns.
            guard state.isVisible(id) else { return true }
            return wrong.contains(id) && window.corrections < 2
        }
    }

    /// The windows that are not where the state says.
    private func misplaced(in layout: Layout) -> [WindowID] {
        let displays = layout.frames
        guard !displays.isEmpty else { return [] }
        let actual = System.windowFrames(of: state.focusOrder)
        return state.focusOrder.filter { id in
            guard let window = state.windows[id], !window.isSetAside, let frame = actual[id] else {
                return false
            }
            if state.isVisible(id) {
                return parked.contains(id) || !frame.isReachable(on: displays)
                    || unplaced.contains(id) && !isPlaced(id, at: frame, in: layout)
            }
            // macOS keeps the height of the title bar on screen, so the exact spot varies.
            return !parked.contains(id) || frame.isReachable(on: displays)
        }
    }

    /// Whether a visible window is on the display of its workspace, and fills it if it has to.
    ///
    /// The exact position is left to macOS.
    private func isPlaced(_ id: WindowID, at frame: Frame, in layout: Layout) -> Bool {
        guard layout.display(under: frame) == display(of: id) else { return false }
        return destination(of: id, in: layout).map { !layout.isTooSmall(frame, for: $0) } ?? true
    }

    /// Notes where the visible windows are, for when these displays come back.
    ///
    /// macOS has already moved the windows when it reports a display change, so this cannot wait.
    private func rememberPlaces() {
        let layout = System.layout()
        guard layout == settledLayout, !layout.displays.isEmpty else { return }
        let shown = state.windows.keys.filter {
            state.isVisible($0) && !parked.contains($0) && !unplaced.contains($0)
        }
        let actual = System.windowFrames(of: shown)
        places.remember(
            shown.reduce(into: [:]) { frames, id in
                guard let frame = actual[id], frame.isReachable(on: layout.frames) else { return }
                frames[id] = frame
            }, in: layout)
    }

    private func restoreEverything() {
        // Nothing returns a window later, so each app gets one more chance.
        for app in apps.values { app.pausedUntil = nil }
        for id in parked {
            alarm(Self.workLimit)
            restore(id)
        }
        // A display can be gone, and its windows not back yet.
        let displays = System.layout().frames
        let actual = System.windowFrames(of: tracked.keys)
        for (id, window) in tracked
        where state.isVisible(id) && !parked.contains(id)
            && actual[id]?.isReachable(on: displays) == false
        {
            guard let app = apps[window.pid], let frame = frame(of: id, window.element, app) else {
                continue
            }
            _ = call("move", app, window: id) {
                try window.element.move(to: frame.reachable(on: displays))
            }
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
        guard !isSwitching || app.spent < Self.switchLimit else {
            calls.append(
                CallRecord(
                    call: name, window: window?.rawValue, pid: app.info.pid, result: "over_limit",
                    ms: 0))
            app.isOverLimit = true
            return nil
        }
        let start = clock.now
        var result = "ok"
        defer {
            if isSwitching { app.spent += clock.now - start }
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
        work(cause: cause, trigger: trigger, isReported: false) {
            body()
            return "ok"
        }
    }

    /// Runs one piece of work. macOS ends the program if the work never finishes, and `launchd`
    /// starts it again.
    ///
    /// The journal gets it when it changed something, when a call failed, or when `isReported`.
    /// With `onlyLooks`, the body moves no window, so the places are read again after it only when a
    /// person dragged a window to another display.
    private func work(
        cause: String, trigger: String, isReported: Bool, onlyLooks: Bool = false,
        _ body: () -> String
    ) {
        guard !isWorking else {
            _ = body()
            return
        }
        isWorking = true
        written = nil
        calls = []
        moves = []
        for app in apps.values { app.spent = .zero }
        let before = state
        knownWindows = Set(before.windows.keys)
        let parkedBefore = parked
        let placesBefore = places
        let start = clock.now
        alarm(Self.workLimit)
        followDrags()
        // A person can have moved or resized a window since the last piece of work.
        if standby == nil, !isReading { rememberPlaces() }
        let result = body()
        if standby == nil, !onlyLooks || !moves.isEmpty { rememberPlaces() }
        alarm(0)
        isWorking = false
        let changed = state != before || parkedBefore != parked || !moves.isEmpty
        // Parking a window has saved already, and often nothing changes after that.
        if changed || places != placesBefore { save(ifNotWritten: true) }
        let failed = calls.contains { $0.result != "ok" }
        if changed || isReported || failed {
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
        let current = Set(state.windows.keys)
        func list(_ action: String, _ windows: Set<WindowID>) -> [String] {
            windows.map(\.rawValue).sorted().map { "\(action) \($0)" }
        }
        let actions =
            list("open", current.subtracting(knownWindows))
            + list("close", knownWindows.subtracting(current))
            + parked.subtracting(parkedBefore).map { "park \($0.rawValue)" }.sorted()
            + parkedBefore.subtracting(parked).map { "restore \($0.rawValue)" }.sorted() + moves
        let entry = Entry(
            seq: journal.nextNumber, time: .now, cause: cause, trigger: trigger, result: result,
            ms: ms, active: state.active.name, previous: state.previous?.name,
            focused: state.focused?.rawValue, displays: shownWorkspaces(), actions: actions,
            calls: calls)
        journal.append(entry)
        onEntry(entry)
    }

    /// Which display shows which workspace.
    private func shownWorkspaces() -> [Entry.Shown] {
        zip(System.layout().displays, state.shown).map {
            Entry.Shown(id: $0.id, workspace: $1.name)
        }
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

    /// With `ifNotWritten`, it does nothing when this piece of work wrote the same a moment ago.
    /// Never use it before parking a window, because someone can have changed the file since.
    @discardableResult
    private func save(ifNotWritten: Bool = false) -> Bool {
        guard standby == nil else { return false }
        let windows = state.focusOrder.compactMap { id -> SavedState.SavedWindow? in
            guard let window = state.windows[id], let pid = tracked[id]?.pid else { return nil }
            return SavedState.SavedWindow(
                id: id.rawValue, pid: pid, workspace: window.workspace.name,
                parked: parked.contains(id), unplaced: unplaced.contains(id) ? true : nil)
        }
        let saved = SavedState(
            bootSession: Storage.bootSession, active: state.active.name,
            previous: state.previous?.name, main: state.shown.first?.name,
            windows: windows + remembered.values,
            places: SavedState.layouts(of: places),
            unfinishedStarts: unfinishedStarts)
        return ifNotWritten && saved == written || write(saved)
    }

    private func write(_ saved: SavedState) -> Bool {
        do {
            try environment.storage.save(saved)
            written = saved
            // The windows that stayed on screen get new chances.
            if cannotSave { for id in tracked.keys { tracked[id]?.corrections = 0 } }
            cannotSave = false
            return true
        } catch {
            // One message, because this repeats with every change.
            if !cannotSave { Log.error("cannot save the state: \(error)") }
            cannotSave = true
            written = nil
            return false
        }
    }

    // MARK: - The menu bar

    func menuTitle() -> MenuBar.Title {
        guard standby == nil else { return MenuBar.Title(parts: [], hasProblem: true) }
        let parts = zip(System.layout().displays, state.shown).map { display, workspace in
            MenuBar.Title.Part(
                workspace: workspace.name, display: display.name,
                isActive: workspace == state.active)
        }
        return MenuBar.Title(
            parts: parts,
            hasProblem: cannotSave || settingsMistake != nil || !programs.failures.isEmpty
                || System.secureInputHolder() != nil)
    }

    /// `nil` while it is not managing windows.
    func menuContent() -> MenuContent? {
        guard standby == nil else { return nil }
        // Otherwise a window that was dragged a moment ago is in the wrong place of the list.
        noteWindows()
        return MenuContent(
            state: state, shortcuts: settings.shortcuts,
            displays: System.layout().displays.map(\.name)
        ) { appName(of: $0) }
    }

    /// The windows by workspace. In each one, the most recently used first.
    func menuWindows() -> [(workspace: String, windows: [(id: WindowID, title: String)])] {
        // Frozen apps must not keep the menu closed.
        let end = clock.now + .milliseconds(500)
        return Set(state.windows.values.map(\.workspace)).sorted().map { workspace in
            let ids = state.focusOrder.filter { state.windows[$0]?.workspace == workspace }
            return (
                workspace.name,
                ids.map { id in
                    (
                        id: id,
                        title: clock.now < end
                            ? menuTitle(of: id) : appName(of: id) ?? "Unknown app"
                    )
                }
            )
        }
    }

    private func menuTitle(of id: WindowID) -> String {
        let app = appName(of: id) ?? "Unknown app"
        guard let window = tracked[id], let owner = apps[window.pid],
            let title = call("title", owner, window: id, { try window.element.title() }),
            !title.isEmpty
        else { return app }
        let limit = 60
        return "\(app) – \(title.count > limit ? title.prefix(limit) + "…" : title)"
    }

    private func appName(of id: WindowID) -> String? {
        tracked[id].flatMap { apps[$0.pid]?.info.name }
    }

    // MARK: - Reports

    /// Everything a client can know about the windows, the workspaces, and the displays.
    func report(hasTitles: Bool = true) -> StateReport {
        noteWindows()
        let actual = System.windowFrames(of: state.focusOrder)
        let layout = System.layout()
        let displays = zip(layout.displays, state.shown).enumerated().map { index, pair in
            StateReport.DisplayReport(
                id: pair.0.id, name: pair.0.name, main: index == 0, workspace: pair.1.name,
                frame: WindowFrame(pair.0.frame), usable: WindowFrame(pair.0.usable))
        }
        // `nil` for a moment after a display disconnects.
        func display(of workspace: Workspace) -> String? {
            let index = state.display(of: workspace)
            return displays.indices.contains(index) ? displays[index].id : displays.first?.id
        }
        let windows = state.focusOrder.compactMap { id -> StateReport.WindowReport? in
            guard let window = state.windows[id], let item = tracked[id], let app = apps[item.pid]
            else { return nil }
            // The app knows its frame at once, and the window server a moment later.
            let frame =
                parked.contains(id)
                ? destination(of: id, in: layout)
                : frame(of: id, item.element, app) ?? actual[id]
            return StateReport.WindowReport(
                id: id.rawValue, appId: window.appID, app: app.info.name,
                title: hasTitles
                    ? call("title", app, window: id) { try item.element.title() } ?? "" : "",
                pid: item.pid, workspace: window.workspace.name,
                display: display(of: window.workspace), focused: state.focused == id,
                parked: parked.contains(id), setAside: window.isSetAside,
                frame: frame.map(WindowFrame.init))
        }
        let workspaces = Set(state.windows.values.map(\.workspace)).union(state.shown)
        return StateReport(
            active: state.active.name, previous: state.previous?.name,
            focused: state.focused?.rawValue,
            workspaces: workspaces.sorted().map { workspace in
                StateReport.WorkspaceReport(
                    name: workspace.name, display: display(of: workspace),
                    visible: state.shown.contains(workspace), active: workspace == state.active,
                    windows: windows.filter { $0.workspace == workspace.name }.map(\.id))
            }, displays: displays, windows: windows)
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
        if cannotSave { problems.append(.notSaved(environment.storage.directory.path)) }
        if let settingsMistake { problems.append(.invalidSettings(settingsMistake)) }
        if !programs.failures.isEmpty {
            problems.append(
                .programFailed(
                    programs.failures.sorted { $0.key < $1.key }.map { name, failure in
                        name == Programs.initName
                            ? "`init` \(failure)." : "The program of \(name) \(failure)."
                    }))
        }
        if System.hasStageManager() { problems.append(.stageManager) }
        if let failed = shortcuts?.failed, !failed.isEmpty {
            problems.append(.shortcutsRefused(failed.map(\.name)))
        }
        let denied = apps.values.filter(\.isDenied).map(\.info.name).sorted()
        if !denied.isEmpty { problems.append(.appsNotAllowed(denied)) }
        let silent = apps.values.filter(isPaused).map(\.info.name).sorted()
        if !silent.isEmpty { problems.append(.appsNotAnswering(silent)) }
        if standby == nil {
            let wrong = misplaced(in: System.layout())
            if !wrong.isEmpty { problems.append(.windowsMisplaced(wrong.map(\.rawValue))) }
        }
        return Diagnosis(
            ok: problems.isEmpty, status: standby == nil ? "managing" : "standby",
            problems: problems, windows: state.windows.count,
            displays: System.layout().displays.count, lastCrash: lastCrash,
            settingsFile: settingsFile.path)
    }

    /// Everything that helps to find a bug, without the titles of the windows.
    func diagnostics() -> String {
        Diagnostics(
            started: started, settings: settingsReport(), diagnosis: diagnose(),
            state: standby == nil ? report(hasTitles: false) : nil,
            facts: [
                ("Keyboard layout", environment.keyboardLayout() ?? "unknown"),
                ("Permission", environment.isTrusted() ? "yes" : "no"),
                ("Other window manager", environment.otherManager() ?? "none"),
                ("Screen is locked", environment.isLocked() ? "yes" : "no"),
                ("Standby", standby.map { "\($0)" } ?? "no"),
                ("Settings file", Diagnostics.describe(settingsFile)),
                (
                    "Program `init`",
                    Diagnostics.describe(declaredInit ?? environment.storage.initFile)
                ),
            ], windows: windowDetails(), apps: appDetails(), journal: journal.last(1_000)
        ).text
    }

    /// What `state` does not say about each window.
    private func windowDetails() -> [String] {
        guard standby == nil else { return [] }
        let layout = System.layout()
        let actual = System.windowFrames(of: state.focusOrder)
        let wrong = Set(misplaced(in: layout))
        return state.focusOrder.map { id in
            let notes = [
                parked.contains(id) ? "parked" : nil,
                unplaced.contains(id) ? "not placed yet" : nil,
                wrong.contains(id) ? "MISPLACED" : nil,
                tracked[id].map { "\($0.corrections) corrections" },
                tracked[id] == nil ? "NOT TRACKED" : nil,
            ].compactMap(\.self)
            return "\(id.rawValue): is at \(Diagnostics.describe(actual[id])), returns to "
                + "\(Diagnostics.describe(destination(of: id, in: layout))), "
                + notes.joined(separator: ", ")
        }
    }

    private func appDetails() -> [String] {
        apps.values.sorted { $0.info.pid < $1.info.pid }.map { app in
            let notes = [
                app.observer == nil ? "not observed" : "observed",
                app.isDenied ? "NOT ALLOWED" : nil,
                isPaused(app) ? "NOT ANSWERING for \(app.pause)" : nil,
            ].compactMap(\.self)
            return "\(app.info.pid): \(app.info.bundleID), \(notes.joined(separator: ", "))"
        }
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

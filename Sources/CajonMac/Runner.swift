import AppKit
import CajonCore
import CajonProtocol
package import Foundation

/// The running program: the manager, its menu, its socket, and what macOS reports.
package final class Runner {
    /// A global, because an optimized build frees a local one before its event loop ends.
    package static let shared = Runner()

    private let storage: Storage
    private let manager: Manager
    private let updates = Updates(current: version)
    private var server: ControlServer?
    private var menu: MenuBar?
    private let cover = ParkedCover()
    private lazy var permission = PermissionWindow(
        help: { [weak self] in
            PermissionHelp.needed(
                for: self?.manager.diagnose().problems ?? [], app: Installation.app)
        }, check: { [weak self] in self?.checkStatus() })
    /// A person who sees nothing opens the app again.
    private lazy var reopening = Reopening { [weak self] in self?.permission.show() }
    /// Counts the reports of a wake or a display change.
    private var lastReport = 0
    private var wasLocked = false
    private var signals: [any DispatchSourceSignal] = []
    private var timer: Timer?
    private var minuteTimer: Timer?
    private var runningApps: NSKeyValueObservation?
    private var isEvaluating = false
    private var tokens: [any NSObjectProtocol] = []

    /// Tests pass an environment that has only their own windows.
    init(environment: Manager.Environment = .standard(storage: .standard)) {
        storage = environment.storage
        manager = Manager(environment: environment)
    }

    /// Whether a manager answers, in this program or in another one.
    package static var isRunning: Bool {
        // No answer means that none is running.
        guard let other = try? LocalSocket.connect(to: Storage.standard.socket) else {
            return false
        }
        close(other)
        return true
    }

    /// Uses the settings of a file instead of the saved ones.
    package func declare(_ file: URL) throws { try manager.declare(file) }

    /// Uses another program as `init`.
    package func declareInit(_ file: URL) { manager.declareInit(file) }

    /// Runs until it is told to quit.
    package func run() -> Never {
        run(watchingOtherApps: true)
    }

    func run(watchingOtherApps: Bool) -> Never {
        findCommandInPrograms()
        do {
            try storage.prepare()
            server = try ControlServer(path: storage.socket) { [weak self] request, client in
                self?.answer(request, client)
            }
        } catch let error as SocketError where error.code == EADDRINUSE {
            // Success, so that `launchd` does not start it again and again.
            Log.error("already running")
            exit(0)
        } catch {
            Log.error(Self.startFailure(error, in: storage))
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = reopening
        menu = MenuBar(source: menuSource())
        manager.onEntry = { [weak self] entry in self?.publish(entry) }
        manager.onChange = { [weak self] in self?.updateScreen() }
        quitOnSignals()
        // Homebrew, a logout, and `osascript` ask the app to quit, without a signal.
        observe(.default, NSApplication.willTerminateNotification) { runner, _ in runner.quit() }
        if watchingOtherApps { observeWorkspace() }
        manager.start()
        if manager.standby == .noPermission { askForPermission() }
        updateScreen()
        // Nothing reports a change of the permission or of Secure Input, or that the Mac was
        // unlocked.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkStatus()
                if watchingOtherApps { self?.checkForUpdate() }
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if watchingOtherApps {
            // A window manager that does not use AppKit is not reported when it starts or quits.
            let minute = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.manager.evaluate() }
            }
            minute.tolerance = 10
            RunLoop.main.add(minute, forMode: .common)
            minuteTimer = minute
        }
        app.run()
        exit(0)
    }

    /// The error of a socket does not name the file, which can be the socket or its lock.
    static func startFailure(_ error: any Error, in storage: Storage) -> String {
        "cannot start: \(error)"
            + (error is SocketError ? ". It uses \(storage.socket) and \(storage.socket).lock" : "")
    }

    private func checkStatus() {
        manager.evaluate(lookingForOtherManager: false)
        let isLocked = System.isLocked()
        if wasLocked, !isLocked { checkSoon("unlocked") }
        wasLocked = isLocked
        // It updates the screen when it looked.
        if !manager.noteWindows() { updateScreen() }
    }

    private func checkForUpdate() {
        updates.checkIfDue(isAllowed: manager.settings.checksForUpdates)
    }

    /// Lets `init` and the programs of the shortcuts run `cajon`, also when no folder of the PATH
    /// has it.
    private func findCommandInPrograms() {
        guard let folder = Installation.programs?.path else { return }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        // Nothing else reads the environment yet. It fails only for a name that is not valid.
        _ = unsafe setenv("PATH", "\(folder):\(path)", 1)
    }

    private func quit() {
        manager.stop()
        server?.stop()
        exit(0)
    }

    private func updateScreen() {
        menu?.show(manager.menuTitle())
        cover.show(over: manager.parkedStrips())
    }

    private func menuSource() -> MenuBar.Source {
        MenuBar.Source(
            content: { [weak self] in self?.manager.menuContent() },
            problems: { [weak self] in self?.manager.diagnose().problems ?? [] },
            windows: { [weak self] in self?.manager.menuWindows() ?? [] },
            perform: { [weak self] command in
                // The journal has the reason when it is refused, for example for a closed window.
                _ = try? self?.manager.perform(
                    command, cause: "menu", trigger: Request.command(command).line)
            },
            reload: { [weak self] in
                // The menu bar then shows the mistake.
                _ = try? self?.manager.reload(cause: "menu", trigger: Request.reload.line)
            },
            openSettings: { [weak self] in self?.openSettings() },
            showSteps: { [weak self] in self?.permission.show() },
            copyDiagnostics: { [weak self] in self?.copyDiagnostics() },
            update: { [weak self] in
                self?.updates.newer.map { MenuBar.Update(version: $0, how: Self.howToUpdate) }
            },
            quit: { [weak self] in self?.quit() })
    }

    private static var howToUpdate: String {
        if LoginItem.isFromModule { return "Update the cajon input of your flake, and rebuild" }
        if Installation.app == "/Applications/cajon.app" { return "Run brew upgrade cajon" }
        return "Run nix run github:anntnzrb/cajon#install"
    }

    private func openSettings() {
        do {
            let file = try manager.settingsFileToEdit()
            if !NSWorkspace.shared.open(file) {
                // No app opens JSON on this Mac.
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
        } catch {
            Log.error("cannot write the settings file: \(error)")
        }
    }

    private func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(manager.diagnostics(), forType: .string)
    }

    private func askForPermission() {
        guard getppid() == 1 else {
            // macOS then asks for the terminal, or another program that started this one.
            Log.error(
                "macOS does not let the app that started cajon, such as your terminal, control "
                    + "windows. Allow that app: \(Installation.page("docs/install.md"))")
            PermissionWindow.ask()
            return
        }
        PermissionWindow.ask()
        // Before macOS 27.3, macOS shows its own question.
        if PermissionHelp.asksInSteps { permission.show() }
    }

    private func quitOnSignals() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            // The source below receives the signal instead.
            _ = signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.quit() }
            }
            source.activate()
            signals.append(source)
        }
    }

    // MARK: - Reports from macOS

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        observe(center, NSWorkspace.didLaunchApplicationNotification) { runner, app in
            // Another manager must stand cajon down before its windows are managed.
            runner.manager.evaluate()
            if let info = app.flatMap(Manager.AppInfo.init) { runner.manager.appStarted(info) }
        }
        observe(center, NSWorkspace.didTerminateApplicationNotification) { runner, app in
            if let app { runner.manager.appQuit(app.processIdentifier) }
        }
        // macOS reports apps without a Dock icon here too, which didLaunch does not.
        runningApps = NSWorkspace.shared.observe(\.runningApplications, options: []) {
            [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.evaluateSoon() }
            }
        }
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ] {
            observe(center, name) { runner, app in
                if let app { runner.manager.appChanged(app.processIdentifier) }
            }
        }
        for name in [
            NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            observe(center, name) { runner, _ in runner.checkSoon("wake") }
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { runner, _ in
            runner.manager.displaysChanged()
            runner.checkSoon("displays changed")
        }
    }

    /// Looks for another manager soon. Several changes in a row become one look.
    private func evaluateSoon() {
        guard !isEvaluating else { return }
        isEvaluating = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isEvaluating = false
                self.manager.evaluate()
            }
        }
    }

    /// Waits for macOS and the apps to place their windows after a wake or a display change.
    ///
    /// Displays wake one by one, so each report starts the wait again. The second check is for
    /// slow apps.
    private func checkSoon(_ trigger: String) {
        lastReport += 1
        let report = lastReport
        for delay in [1.0, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.lastReport == report else { return }
                    self.manager.checkEverything(trigger: trigger)
                }
            }
        }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name,
        _ body: @escaping @MainActor (Runner, NSRunningApplication?) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] notification in
            let app =
                notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self, app)
            }
        }
        tokens.append(token)
    }

    // MARK: - Clients

    private func publish(_ entry: Entry) {
        server?.broadcast { debug in line(entry, debug: debug) }
    }

    private func line(_ entry: Entry, debug: Bool) -> Data {
        var entry = entry
        if !debug { entry.calls = nil }
        return encoded(entry)
    }

    private func answer(_ received: Result<Request, RequestError>, _ client: ControlClient) {
        let request: Request
        switch received {
        case .success(let value): request = value
        case .failure(let error):
            refuse(error.rawValue, client)
            return
        }
        let process = client.process
        // The new settings must not get the changes of the `init` from before.
        guard !manager.programs.isFromStoppedInit(process) else {
            client.close()
            return
        }
        // macOS does not say who a program was that is already gone. Its change does not stay.
        let isFromInit =
            process <= 0 || getpgid(process) == -1 || manager.programs.isFromInit(process)
        switch request {
        case .diagnostics:
            client.finish(encoded(DiagnosticsReport(text: manager.diagnostics())))
        case .openapi:
            client.finish(Data(OpenAPI.document.utf8))
        case .doctor:
            client.finish(encoded(manager.diagnose()))
        case .settings:
            client.finish(encoded(manager.settingsReport()))
        case .reload:
            do {
                try manager.reload(
                    cause: "client", trigger: request.line, isFromInit: isFromInit)
                client.finish(encoded(manager.settingsReport()))
            } catch {
                refuse(
                    Refusal.Reason.invalidSettings.rawValue, client,
                    message: "Nothing changed. \(SettingsFile.explanation(of: error))")
            }
        case .change(let change):
            do {
                let unsaved = try manager.change(
                    change, trigger: request.line, isFromInit: isFromInit)
                client.finish(encoded(manager.settingsReport(unsaved: unsaved)))
            } catch {
                refuse(error.rawValue, client)
            }
        case .events(let last, let debug):
            if let last {
                client.finish(
                    manager.journal.last(last).reduce(into: Data()) { lines, entry in
                        lines += line(entry, debug: debug)
                    }, isLines: true)
                return
            }
            client.startStream()
            client.send(encoded(manager.report()))
            client.follow(debug: debug)
        case .state, .command:
            guard manager.standby == nil else {
                refuse("standby", client)
                return
            }
            if case .command(let command) = request {
                do {
                    try manager.perform(command, cause: "client", trigger: request.line)
                } catch {
                    refuse(error.rawValue, client)
                    return
                }
            }
            client.finish(encoded(manager.report()))
        }
    }

    private func refuse(_ error: String, _ client: ControlClient, message: String? = nil) {
        let refusal = Refusal(error, message: message)
        client.finish(encoded(refusal), status: refusal.status)
    }

    private func encoded(_ value: some Encodable) -> Data {
        do {
            return try JSON.line(value)
        } catch {
            Log.error("cannot encode a reply: \(error)")
            return Data(#"{"error":"internal","ok":false}"#.utf8) + Data("\n".utf8)
        }
    }
}

extension Manager.AppInfo {
    /// `nil` for programs without a Dock icon, whose windows the manager ignores.
    init?(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.processIdentifier > 0 else { return nil }
        self.init(
            pid: app.processIdentifier, bundleID: app.bundleIdentifier ?? "",
            name: app.localizedName ?? app.bundleIdentifier ?? "")
    }
}

extension Manager.Environment {
    static func standard(storage: Storage) -> Self {
        Self(
            storage: storage, settings: .standard,
            applications: {
                NSWorkspace.shared.runningApplications.compactMap(Manager.AppInfo.init)
            },
            frontmost: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            isTrusted: { AXIsProcessTrusted() },
            otherManager: System.otherManager,
            isLocked: System.isLocked,
            keyboardLayout: System.keyboardLayout,
            leaveFocus: {
                NSRunningApplication.runningApplications(
                    withBundleIdentifier: "com.apple.finder"
                ).first?.activate()
            })
    }
}

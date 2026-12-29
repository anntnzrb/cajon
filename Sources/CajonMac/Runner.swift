import AppKit
import CajonCore
import CajonProtocol

/// The running program: the manager, its menu, its socket, and what macOS reports.
package final class Runner {
    /// A global, because an optimized build frees a local one before its event loop ends.
    package static let shared = Runner()

    private let storage: Storage
    private let manager: Manager
    private var server: ControlServer?
    private var menu: MenuBar?
    private var signals: [any DispatchSourceSignal] = []
    private var timer: Timer?
    private var tokens: [any NSObjectProtocol] = []

    private init() {
        storage = .standard
        manager = Manager(environment: .standard(storage: storage))
    }

    /// Runs until it is told to quit.
    package func run() -> Never {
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
            Log.error("cannot start: \(error)")
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        menu = MenuBar { [weak self] in self?.quit() }
        manager.onEntry = { [weak self] entry in self?.publish(entry) }
        manager.onChange = { [weak self] in self?.updateMenu() }
        quitOnSignals()
        observeWorkspace()
        manager.start()
        if manager.standby == .noPermission { askForPermission() }
        updateMenu()
        // Nothing reports a change of the permission or of Secure Input.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.manager.standby != nil { self?.manager.evaluate() }
                self?.updateMenu()
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        app.run()
        exit(0)
    }

    private func quit() {
        manager.stop()
        server?.stop()
        exit(0)
    }

    private func updateMenu() {
        let problem = manager.problem
        menu?.show(
            workspace: manager.standby == nil ? manager.state.active.name : nil, problem: problem)
    }

    private func askForPermission() {
        // Swift 6 refuses the constant for this key, because it is a mutable global.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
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
            runner.manager.evaluate()
            if let info = app.flatMap(Manager.AppInfo.init) { runner.manager.appStarted(info) }
        }
        observe(center, NSWorkspace.didTerminateApplicationNotification) { runner, app in
            if let app { runner.manager.appQuit(app.processIdentifier) }
            runner.manager.evaluate()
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
            runner.checkSoon("displays changed")
        }
    }

    /// macOS needs a moment to place its windows after a wake or a display change.
    private func checkSoon(_ trigger: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.manager.checkEverything(trigger: trigger) }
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
        switch request {
        case .openapi:
            client.finish(Data(OpenAPI.document.utf8))
        case .doctor:
            client.finish(encoded(manager.diagnose()))
        case .events(let last, let debug):
            client.startStream()
            client.send(encoded(manager.report()))
            for entry in manager.journal.entries.suffix(last) {
                client.send(self.line(entry, debug: debug))
            }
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

    private func refuse(_ error: String, _ client: ControlClient) {
        let refusal = Refusal(error)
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

extension Manager {
    /// The most important problem, in a few words, for the menu bar.
    var problem: String? {
        switch standby {
        case .noPermission: "Needs permission to control windows"
        case .otherManager(let name): "Waiting for \(name) to quit"
        case .repeatedCrashes: "Stopped after repeated crashes"
        case nil: System.secureInputHolder().map { "\($0) blocks the shortcuts" }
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
            storage: storage, settings: .standard, shortcuts: ShortcutTable.standard,
            applications: {
                NSWorkspace.shared.runningApplications.compactMap(Manager.AppInfo.init)
            },
            frontmost: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            isTrusted: { AXIsProcessTrusted() },
            otherManager: System.otherManager,
            leaveFocus: {
                NSRunningApplication.runningApplications(
                    withBundleIdentifier: "com.apple.finder"
                ).first?.activate()
            })
    }
}

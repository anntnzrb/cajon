import AppKit
import CajonProtocol

/// What a person has to do before cajon can control windows.
nonisolated struct PermissionHelp: Equatable {
    let title: String
    let text: String
    let steps: [String]
    let note: String

    /// macOS ignores the entry of a copy with another signature, and still shows it.
    private static func old(_ sign: String) -> String {
        "Is cajon \(sign) already? Then the entry is from another copy, and does not work. "
            + "Select it, click −, and add it again with +."
    }

    /// macOS 27.3 renamed the setting, and replaced the switch of each app with a list.
    static func missing(hasSwitch: Bool, place: String) -> Self {
        Self(
            title: "Allow cajon to control windows",
            text: "cajon shows, hides, and focuses the windows of your apps. macOS lets it do "
                + "that only after you allow it. It needs no other permission.",
            steps: hasSwitch
                ? [
                    "Click Open System Settings.",
                    "Turn on cajon under Device Control and Data Access.",
                ]
                : [
                    "Click Open System Settings.",
                    "Click +, and choose cajon under Recently Requested, or in \(place).",
                    "Choose Override System Protections, not Choose Apps.",
                    "Click OK next to each warning. macOS shows the same ones for every app with "
                        + "this permission.",
                    "Choose Allow System & App Protection Override, and enter your password.",
                ], note: old(hasSwitch ? "turned on" : "in the list"))
    }

    /// The other button of macOS is the bigger one, so this is easy to choose by accident.
    static func incomplete(_ problem: String) -> Self {
        Self(
            title: "cajon can control only some apps",
            text: "\(problem) Their windows stay where they are when you switch workspaces.",
            steps: [
                "Click Open System Settings.",
                "Select cajon, and click −.",
                "Click +, choose cajon again, and then Override System Protections.",
            ], note: "If you want it like this, close this window.")
    }

    /// `nil` when macOS allows everything that cajon needs.
    static func needed(for problems: [Diagnosis.Problem], app: String?) -> Self? {
        for problem in problems {
            switch Diagnosis.Problem.Code(rawValue: problem.code) {
            case .noPermission:
                return missing(hasSwitch: !asksInSteps, place: place(of: app))
            case .appsNotAllowed: return incomplete(problem.message)
            default: continue
            }
        }
        return nil
    }

    /// Where a person finds this copy. The Nix ways install it in the home folder.
    static func place(of app: String?) -> String {
        let home = NSHomeDirectory() + "/Applications/"
        return app?.hasPrefix(home) == true
            ? "the Applications folder of your home folder" : "the Applications folder"
    }

    /// Whether macOS has the longer way, and no longer shows a question by itself.
    static var asksInSteps: Bool {
        if #available(macOS 27.3, *) { true } else { false }
    }
}

/// Shows the steps beside System Settings, and closes when they are done.
final class PermissionWindow {
    private static let settings =
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        + "?Privacy_Accessibility"
    private static let width = 400.0

    private let help: () -> PermissionHelp?
    /// Makes cajon look at the permission again, because macOS does not report a change.
    private let check: () -> Void
    private var window: NSWindow?
    private var shown: PermissionHelp?
    private var timer: Timer?

    init(help: @escaping () -> PermissionHelp?, check: @escaping () -> Void) {
        self.help = help
        self.check = check
    }

    /// Does nothing when the permission is there.
    func show() {
        guard help() != nil else { return }
        let window =
            window
            ?? NSWindow(
                contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true
            )
        if self.window == nil {
            window.title = "cajon"
            window.isReleasedWhenClosed = false
            // The steps have to stay readable while the person follows them.
            window.level = .floating
            window.collectionBehavior = .moveToActiveSpace
            self.window = window
        }
        let wasVisible = window.isVisible
        update()
        if !wasVisible { window.center() }
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        if window?.isVisible == true { check() }
        update()
    }

    private func update() {
        let help = help()
        guard let help, window?.isVisible == true || timer == nil else {
            close()
            return
        }
        guard help != shown, let window else { return }
        shown = help
        let content = Self.view(help, open: { [weak self] in self?.openSettings() }) {
            [weak self] in self?.close()
        }
        // Keep the top where it is, because the texts have different heights.
        let top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.setFrameTopLeftPoint(top)
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        shown = nil
        window?.close()
    }

    private func openSettings() {
        Self.openSettings()
        guard let window, let screen = window.screen?.visibleFrame else { return }
        // System Settings opens in the middle.
        window.setFrameTopLeftPoint(
            NSPoint(x: screen.maxX - window.frame.width - 20, y: screen.maxY - 20))
    }

    static func openSettings() {
        // This also puts cajon under Recently Requested again, which macOS soon forgets.
        if PermissionHelp.asksInSteps { ask() }
        guard let url = URL(string: settings), NSWorkspace.shared.open(url) else {
            Log.error("cannot open System Settings")
            return
        }
    }

    /// Asks macOS. Before macOS 27.3 it shows a question. Since then it only adds cajon to
    /// Recently Requested, behind the + button.
    static func ask() {
        // Swift 6 refuses the constant for this key, because it is a mutable global.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // MARK: - The content

    static func view(
        _ help: PermissionHelp, open: @escaping () -> Void, later: @escaping () -> Void
    ) -> NSView {
        let title = label(help.title, width: width)
        title.font = .preferredFont(forTextStyle: .title2)
        let steps = NSStackView(
            views: help.steps.enumerated().map { index, step in
                let number = label("\(index + 1).", width: 18)
                number.textColor = .secondaryLabelColor
                let row = NSStackView(views: [number, label(step, width: width - 26)])
                row.alignment = .firstBaseline
                return row
            })
        steps.orientation = .vertical
        steps.alignment = .leading
        let note = label(help.note, width: width)
        note.font = .preferredFont(forTextStyle: .subheadline)
        note.textColor = .secondaryLabelColor
        let laterButton = ActionButton("Later", later)
        laterButton.keyEquivalent = "\u{1b}"
        let openButton = ActionButton("Open System Settings", open)
        openButton.keyEquivalent = "\r"
        let buttons = NSStackView()
        buttons.addView(laterButton, in: .trailing)
        buttons.addView(openButton, in: .trailing)
        let content = NSStackView(
            views: [title, label(help.text, width: width), steps, note, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        return content
    }

    private static func label(_ text: String, width: Double) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        label.widthAnchor.constraint(equalToConstant: width).isActive = true
        return label
    }

    private final class ActionButton: NSButton {
        private var run: () -> Void = {}

        convenience init(_ title: String, _ run: @escaping () -> Void) {
            self.init(title: title, target: nil, action: #selector(choose))
            self.run = run
            target = self
        }

        @objc private func choose() { run() }
    }
}

/// Hears when the app is opened again while it runs.
final class Reopening: NSObject, NSApplicationDelegate {
    private let reopened: () -> Void

    init(_ reopened: @escaping () -> Void) { self.reopened = reopened }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        reopened()
        return false
    }
}

/// macOS runs a downloaded app from a temporary folder until a person moves it.
package enum TemporaryCopy {
    /// Says what to do instead of starting, because the login item would be gone after a restart.
    package static func explain() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let alert = NSAlert()
        alert.messageText = "Move cajon to the Applications folder"
        alert.informativeText =
            "macOS runs this copy from a temporary folder, so it would stop working later. "
            + "Move cajon to the Applications folder in Finder, and open it again."
        NSApplication.shared.activate()
        alert.runModal()
    }
}

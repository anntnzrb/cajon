import AppKit
import CajonCore
import CajonProtocol

/// Shows the workspace of each display, whether something needs attention, and a menu.
///
/// The menu is a normal one of macOS, so the keyboard and VoiceOver work in it. It is built each
/// time that it opens.
final class MenuBar: NSObject, NSMenuDelegate {
    /// What the item in the bar shows.
    struct Title: Equatable {
        struct Part: Equatable {
            let workspace: String
            let display: String
            let isActive: Bool
        }

        /// The main display first. Empty while the manager is not managing windows.
        let parts: [Part]
        let hasProblem: Bool
    }

    /// A newer version of the program.
    struct Update {
        let version: String
        /// What to do to get it, which depends on who installed the app.
        let how: String
    }

    /// What the menu needs from the manager when it opens.
    struct Source {
        let content: () -> MenuContent?
        let problems: () -> [Diagnosis.Problem]
        /// The windows of each workspace, with their titles. This asks every app.
        let windows: () -> [(workspace: String, windows: [(id: WindowID, title: String)])]
        let perform: (Command) -> Void
        let reload: () -> Void
        let openSettings: () -> Void
        let copyDiagnostics: () -> Void
        let update: () -> Update?
        let quit: () -> Void
    }

    /// What an item does. The item keeps it, because it does not keep its target.
    private final class Choice {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    private static let releases = "https://github.com/anntnzrb/cajon/releases/latest"
    private static let permission =
        "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        + "?Privacy_Accessibility"

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let source: Source
    private let windowsMenu = NSMenu()
    private var title: Title?
    let menu = NSMenu()

    init(source: Source) {
        self.source = source
        super.init()
        for menu in [menu, windowsMenu] {
            menu.autoenablesItems = false
            menu.delegate = self
        }
        item.menu = menu
    }

    func show(_ title: Title) {
        // Drawing the same title again would wake the display server for nothing.
        guard title != self.title else { return }
        self.title = title
        item.button?.attributedTitle = Self.text(title)
        let shown = title.parts.map { part in
            "workspace \(part.workspace)" + (title.parts.count > 1 ? " on \(part.display)" : "")
        }
        item.button?.setAccessibilityLabel(
            (["cajon"] + (shown.isEmpty ? ["waiting"] : shown)
                + (title.hasProblem ? ["needs attention"] : [])).joined(separator: ", "))
    }

    /// Such as `3 │ 10`, where the workspace without the keyboard is dimmed.
    static func text(_ title: Title) -> NSAttributedString {
        let font = NSFont.menuBarFont(ofSize: 0)
        func part(_ text: String, _ color: NSColor) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        }
        let text = NSMutableAttributedString()
        for shown in title.parts {
            if text.length > 0 { text.append(part(" │ ", .tertiaryLabelColor)) }
            text.append(part(shown.workspace, shown.isActive ? .labelColor : .secondaryLabelColor))
        }
        if title.parts.isEmpty { text.append(part("–", .labelColor)) }
        if title.hasProblem { text.append(part(" ⚠︎", .labelColor)) }
        return text
    }

    // MARK: - The menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        // The menu with the windows is used again, and can be in one item only.
        for item in menu.items { item.submenu = nil }
        menu.removeAllItems()
        if menu === windowsMenu {
            addWindows(to: menu)
        } else {
            addProblems(to: menu)
            addWorkspaces(to: menu)
            addTools(to: menu)
        }
    }

    private func addProblems(to menu: NSMenu) {
        let problems = source.problems()
        guard !problems.isEmpty else { return }
        for problem in problems {
            let line = label(Self.plain(problem.message))
            line.subtitle = Self.plain(problem.menuFix ?? problem.fix)
            line.image = NSImage(
                systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Problem")
            menu.addItem(line)
        }
        let permissions: [Diagnosis.Problem.Code] = [.noPermission, .appsNotAllowed]
        if problems.contains(where: { permissions.map(\.rawValue).contains($0.code) }) {
            menu.addItem(button("Open System Settings…") { Self.open(Self.permission) })
        }
        menu.addItem(.separator())
    }

    /// The marks around a command are for a terminal.
    private static func plain(_ text: String) -> String { text.replacing("`", with: "") }

    private func addWorkspaces(to menu: NSMenu) {
        guard let content = source.content() else { return }
        for section in content.sections {
            if let title = section.title { menu.addItem(.sectionHeader(title: title)) }
            for row in section.rows {
                let item = item(for: row, .workspace(row.workspace))
                switch row.mark {
                case .active: item.state = .on
                case .visible: item.state = .mixed
                case .none: item.state = .off
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let send = NSMenu()
        send.autoenablesItems = false
        for row in content.destinations { send.addItem(item(for: row, .send(row.workspace, nil))) }
        menu.addItem(submenu("Send Window To", send, isEnabled: !content.destinations.isEmpty))
        let hasWindows = content.sections.flatMap(\.rows).contains { !$0.apps.isEmpty }
        menu.addItem(submenu("Windows", windowsMenu, isEnabled: hasWindows))
        menu.addItem(.separator())
    }

    private func item(for row: MenuContent.Row, _ command: Command) -> NSMenuItem {
        button(row.title, shortcut: row.shortcut) { [source] in source.perform(command) }
    }

    private func addWindows(to menu: NSMenu) {
        for group in source.windows() {
            menu.addItem(.sectionHeader(title: "Workspace \(group.workspace)"))
            for window in group.windows {
                menu.addItem(button(window.title) { [source] in source.perform(.focus(window.id)) })
            }
        }
    }

    private func addTools(to menu: NSMenu) {
        menu.addItem(button("Reload Settings", source.reload))
        menu.addItem(button("Open Settings File", source.openSettings))
        menu.addItem(button("Copy Diagnostics", source.copyDiagnostics))
        menu.addItem(button("Manual") { Self.open(Installation.page("docs/manual.md")) })
        menu.addItem(.separator())
        if let update = source.update() {
            let item = button("Update Available: \(update.version)") { Self.open(Self.releases) }
            item.subtitle = update.how
            menu.addItem(item)
        }
        menu.addItem(label("Version \(Installation.version)"))
        menu.addItem(button("Quit", source.quit))
    }

    private func button(
        _ title: String, shortcut: Shortcut? = nil, _ run: @escaping () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(chosen), keyEquivalent: "")
        item.target = self
        item.representedObject = Choice(run)
        if let shortcut, let key = shortcut.menuKey {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = shortcut.menuModifiers
        }
        return item
    }

    @objc private func chosen(_ item: NSMenuItem) {
        (item.representedObject as? Choice)?.run()
    }

    private func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu, isEnabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        item.isEnabled = isEnabled
        return item
    }

    private static func open(_ address: String) {
        guard let url = URL(string: address), NSWorkspace.shared.open(url) else {
            Log.error("cannot open \(address)")
            return
        }
    }
}

extension Shortcut {
    /// The key as a menu shows it. `nil` for the few that a menu cannot show.
    fileprivate var menuKey: String? {
        if key.count == 1 { return key }
        if let number = key.hasPrefix("f") ? UInt32(key.dropFirst()) : nil {
            return UnicodeScalar(UInt32(NSF1FunctionKey) + number - 1).map { String($0) }
        }
        return [
            "tab": "\t", "space": " ", "return": "\r", "minus": "-", "equal": "=",
            "leftbracket": "[", "rightbracket": "]", "semicolon": ";", "quote": "'", "comma": ",",
            "period": ".", "slash": "/", "backslash": "\\", "grave": "`",
        ][key]
    }

    fileprivate var menuModifiers: NSEvent.ModifierFlags {
        modifiers.reduce(into: []) { flags, modifier in
            switch modifier {
            case .control: flags.insert(.control)
            case .option: flags.insert(.option)
            case .shift: flags.insert(.shift)
            case .command: flags.insert(.command)
            }
        }
    }
}

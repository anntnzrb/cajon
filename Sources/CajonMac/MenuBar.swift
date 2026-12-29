import AppKit

/// Shows the active workspace, and whether something needs attention.
final class MenuBar: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let quit: () -> Void

    init(quit: @escaping () -> Void) {
        self.quit = quit
        super.init()
        let menu = NSMenu()
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Quit cajon", action: #selector(quitChosen), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
        item.menu = menu
    }

    /// `workspace` is `nil` while the manager is not managing windows.
    func show(workspace: String?, problem: String?) {
        let title = (workspace ?? "–") + (problem == nil ? "" : " ⚠︎")
        // Drawing the same title again would wake the display server for nothing.
        if item.button?.title != title { item.button?.title = title }
        status.title = problem ?? "Workspace \(workspace ?? "–")"
        item.button?.setAccessibilityLabel("cajon, \(status.title)")
    }

    @objc private func quitChosen() {
        quit()
    }
}

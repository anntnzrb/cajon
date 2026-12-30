import AppKit
import CajonCore

/// Covers what macOS still shows of the parked windows.
///
/// macOS then tells their apps that nobody sees them, so many of them stop drawing.
final class ParkedCover {
    private(set) var panels: [NSPanel] = []

    /// Covers these strips, and nothing else.
    func show(over strips: [Frame]) {
        // AppKit measures from the bottom of the main display.
        guard let height = NSScreen.screens.first?.frame.height else { return }
        while panels.count > strips.count { panels.removeLast().close() }
        while panels.count < strips.count { panels.append(Self.panel()) }
        for (panel, strip) in zip(panels, strips) {
            let frame = NSRect(
                x: strip.x, y: height - strip.y - strip.height, width: strip.width,
                height: strip.height)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    private static func panel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.isReleasedWhenClosed = false
        // Only an opaque window counts as a cover, and only when it is above the others.
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.level = .floating
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.animationBehavior = .none
        // Otherwise it counts as a dialog, and a window manager moves it.
        panel.setAccessibilitySubrole(.unknown)
        // It follows the person to another Space, and stays out of Mission Control.
        panel.collectionBehavior = [.transient, .ignoresCycle]
        return panel
    }
}

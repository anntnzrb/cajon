import AppKit
import CajonCore
import Carbon

/// What the manager reads from macOS without the Accessibility permission.
enum System {
    /// The displays, the main one first.
    static func displays() -> [Frame] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        // The capacity matches the buffer.
        guard unsafe CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return []
        }
        return ids.prefix(Int(count)).map { Frame(CGDisplayBounds($0)) }
    }

    /// The position of every window, by number, including windows that are not on screen.
    static func windowFrames() -> [WindowID: Frame] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]]
        return (list ?? []).reduce(into: [:]) { frames, window in
            guard let number = window[kCGWindowNumber] as? UInt32,
                let bounds = window[kCGWindowBounds] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return }
            frames[WindowID(rawValue: number)] = Frame(rect)
        }
    }

    /// The app that stops Option shortcuts, if Secure Input is on.
    static func secureInputHolder() -> String? {
        guard IsSecureEventInputEnabled() else { return nil }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        guard let pid = session?["kCGSSessionSecureInputPID"] as? pid_t else {
            return "an unknown app"
        }
        return NSRunningApplication(processIdentifier: pid)?.localizedName ?? "process \(pid)"
    }

    /// Another window manager, which would fight over the same windows.
    static func otherManager() -> String? {
        let known: Set = [
            "bobko.aerospace", "com.amethyst.Amethyst", "com.barut.OmniWM",
            "com.zachgray.HyprMac", "pl.wojciechkulik.FlashSpace",
            "com.github.karinushka.paneru", "com.lgug2z.komorebi", "org.glidewm.glide",
            "com.saragordic.rooms",
        ]
        let names: Set = [
            "yabai", "yashiki", "yashiki-app", "rift", "tatami", "paneru", "komorebi",
            "spaceman-agent",
        ]
        let app = NSWorkspace.shared.runningApplications.first { app in
            known.contains(app.bundleIdentifier ?? "")
                || names.contains(app.executableURL?.lastPathComponent ?? "")
        }
        return app.map { $0.localizedName ?? $0.bundleIdentifier ?? "another window manager" }
    }
}

extension Frame {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// Whether two frames start at the same place. Apps can round a position.
    func isAt(_ other: Frame) -> Bool {
        abs(x - other.x) <= 2 && abs(y - other.y) <= 2
    }
}

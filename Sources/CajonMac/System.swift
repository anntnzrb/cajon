import AppKit
import CajonCore
import Carbon
import ColorSync

/// What the manager reads from macOS without the Accessibility permission.
enum System {
    /// The displays in use, the main one first.
    static func layout() -> Layout {
        // First, so that a display that connects in between is not here without its screen.
        let ids = activeDisplays()
        let screens = NSScreen.screens
        return Layout(
            ids.map { id in
                let screen = screens.last { $0.cgDirectDisplayID == id }
                let bounds = CGDisplayBounds(id)
                return Display(
                    id: uuid(id), frame: Frame(bounds),
                    usable: screen.map { usable($0, on: bounds) },
                    name: screen?.localizedName ?? "")
            })
    }

    /// Whether a display is in use. It asks much less than `layout`.
    static func hasDisplay() -> Bool { !activeDisplays().isEmpty }

    private static func activeDisplays() -> ArraySlice<CGDirectDisplayID> {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        // The capacity matches the buffer.
        guard unsafe CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return []
        }
        return ids.prefix(Int(count))
    }

    /// AppKit measures from the bottom, and the other calls from the top.
    private static func usable(_ screen: NSScreen, on bounds: CGRect) -> Frame {
        let (whole, part) = (screen.frame, screen.visibleFrame)
        return Frame(
            x: bounds.minX + part.minX - whole.minX, y: bounds.minY + whole.maxY - part.maxY,
            width: part.width, height: part.height)
    }

    /// The number of a display changes when it is connected again, and its UUID does not.
    private static func uuid(_ id: CGDirectDisplayID) -> String {
        guard let uuid = unsafe CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
            let text = CFUUIDCreateString(nil, uuid)
        else { return "display \(id)" }
        return text as String
    }

    /// Whether the lock screen is shown.
    static func isLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as NSDictionary?
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Whether Stage Manager is on. It moves windows by itself.
    static func hasStageManager() -> Bool {
        UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") ?? false
    }

    /// The position of some windows, also when they are not on screen. One that is gone is missing.
    ///
    /// macOS can also list every window. On a Mac with 332 of them, that took 36 times as many
    /// instructions as the 6 that cajon managed.
    static func windowFrames(of windows: some Collection<WindowID>) -> [WindowID: Frame] {
        guard !windows.isEmpty else { return [:] }
        // This call wants the numbers in the place of the pointers, so nothing follows them.
        var numbers = unsafe windows.map { unsafe UnsafeRawPointer(bitPattern: UInt($0.rawValue)) }
        let array = unsafe CFArrayCreate(nil, &numbers, numbers.count, nil)
        // Not Swift dictionaries, because that converts every field of every window for two of them.
        let list = CGWindowListCreateDescriptionFromArray(array) as? [NSDictionary]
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
        // Some have no app bundle, so only the list of processes shows them.
        let names: Set = [
            "yabai", "yashiki", "yashiki-app", "rift", "tatami", "paneru", "komorebi",
            "spaceman-agent",
        ]
        let app = NSWorkspace.shared.runningApplications.first {
            known.contains($0.bundleIdentifier ?? "")
        }
        if let app { return app.localizedName ?? app.bundleIdentifier }
        return processNames().first(where: names.contains)
    }

    /// The names of the running programs, with or without an app bundle.
    static func processNames() -> [String] {
        // More room than there are processes, because some can start in between.
        var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let size = Int32(ids.count * MemoryLayout<pid_t>.stride)
        let count = unsafe proc_listallpids(&ids, size)
        guard count > 0 else { return [] }
        return ids.prefix(Int(count)).compactMap { id in
            var name = [UInt8](repeating: 0, count: 256)
            let length = unsafe proc_name(id, &name, UInt32(name.count))
            return length > 0 ? String(decoding: name.prefix(Int(length)), as: UTF8.self) : nil
        }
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

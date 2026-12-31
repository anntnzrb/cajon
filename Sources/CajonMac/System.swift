import AppKit
import CajonCore
import Carbon
import ColorSync

/// What the manager reads from macOS without the Accessibility permission.
enum System {
    /// The displays in use, the main one first.
    static func layout() -> Layout {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        // The capacity matches the buffer.
        guard unsafe CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return Layout([])
        }
        let screens = NSScreen.screens.reduce(into: [CGDirectDisplayID: NSScreen]()) {
            screens, screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return }
            screens[id] = screen
        }
        return Layout(
            ids.prefix(Int(count)).map { id in
                let screen = screens[id]
                return Display(
                    id: uuid(id), frame: Frame(CGDisplayBounds(id)),
                    usable: screen.map { usable($0, on: CGDisplayBounds(id)) },
                    name: screen?.localizedName ?? "")
            })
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
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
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
        let list = CGWindowListCreateDescriptionFromArray(array) as? [[CFString: Any]]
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

    /// The names of the running programs of the user, with or without an app bundle.
    ///
    /// It is not on the main actor, because Swift then checks the thread again for every byte.
    nonisolated static func processNames() -> [String] {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: geteuid())]
        var size = 0
        // The count matches the query, and the size is the one that macOS asks for.
        guard unsafe sysctl(&query, 4, nil, &size, nil, 0) == 0 else { return [] }
        let stride = unsafe MemoryLayout<kinfo_proc>.stride
        // More room than there are processes, because some can start in between.
        var list = unsafe [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = unsafe list.count * stride
        guard unsafe sysctl(&query, 4, &list, &size, nil, 0) == 0 else { return [] }
        var long = [UInt8](repeating: 0, count: 256)
        return unsafe list.prefix(size / stride).compactMap { process in
            // It ended, but its parent did not ask for its result yet.
            guard unsafe process.kp_proc.p_stat != SZOMB else { return nil }
            let name = unsafe withUnsafeBytes(of: process.kp_proc.p_comm) { name in
                unsafe String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
            }
            // The list cuts the names here, and only another call has the rest.
            guard name.utf8.count >= MAXCOMLEN else { return name }
            let length = unsafe proc_name(process.kp_proc.p_pid, &long, UInt32(long.count))
            return length > 0 ? String(decoding: long.prefix(Int(length)), as: UTF8.self) : nil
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

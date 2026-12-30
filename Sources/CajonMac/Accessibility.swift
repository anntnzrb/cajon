import ApplicationServices
import CajonCore
import MacPrivate

/// A failed Accessibility call.
struct AccessibilityError: Error, Equatable {
    let code: AXError

    /// The name used in the journal.
    var name: String { code.journalName }
}

extension AXError {
    /// The name used in the journal.
    nonisolated var journalName: String {
        switch self {
        case .success: "ok"
        case .cannotComplete: "timeout"
        case .apiDisabled: "not_allowed"
        case .invalidUIElement: "window_gone"
        default: "error_\(rawValue)"
        }
    }
}

/// Every status passes through here, because Swift does not warn when one is ignored.
private func check(_ code: AXError) throws(AccessibilityError) {
    guard code == .success else { throw AccessibilityError(code: code) }
}

/// Typed access to one app or window of the Accessibility API.
struct Element {
    /// What the manager needs to know about a window.
    enum Kind {
        case standard
        case dialog
    }

    let raw: AXUIElement

    static func application(_ pid: pid_t) -> Element {
        Element(raw: AXUIElementCreateApplication(pid))
    }

    /// Limits how long macOS waits for an app on each later call.
    ///
    /// On another element it would apply to that element only, and not to the windows of an app.
    static func setTimeout(seconds: Float) throws(AccessibilityError) {
        try check(AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds))
    }

    func windows() throws(AccessibilityError) -> [Element] {
        let value = try attribute(kAXWindowsAttribute)
        return (value as? [AXUIElement] ?? []).map(Element.init)
    }

    /// The window with the keyboard, if the app has one.
    func focusedWindow() throws(AccessibilityError) -> Element? {
        do {
            let value = try attribute(kAXFocusedWindowAttribute)
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            // The type ID was checked, and `as?` does not work for Core Foundation types.
            // swift-format-ignore: NeverForceUnwrap
            return Element(raw: value as! AXUIElement)
        } catch  where error.code == .noValue || error.code == .attributeUnsupported {
            return nil
        }
    }

    func id() throws(AccessibilityError) -> WindowID {
        var number: CGWindowID = 0
        // The pointer is used only during the call.
        try check(unsafe _AXUIElementGetWindow(raw, &number))
        return WindowID(rawValue: number)
    }

    /// `nil` for menus, popups, and other windows that the manager ignores.
    func kind() throws(AccessibilityError) -> Kind? {
        switch try optional(kAXSubroleAttribute) as? String {
        case kAXStandardWindowSubrole: .standard
        case kAXDialogSubrole, kAXSystemDialogSubrole: .dialog
        default: nil
        }
    }

    func title() throws(AccessibilityError) -> String {
        try optional(kAXTitleAttribute) as? String ?? ""
    }

    func isMinimized() throws(AccessibilityError) -> Bool {
        try optional(kAXMinimizedAttribute) as? Bool ?? false
    }

    func isFullscreen() throws(AccessibilityError) -> Bool {
        try optional("AXFullScreen") as? Bool ?? false
    }

    func isHidden() throws(AccessibilityError) -> Bool {
        try optional(kAXHiddenAttribute) as? Bool ?? false
    }

    func frame() throws(AccessibilityError) -> Frame {
        var position = CGPoint.zero
        var size = CGSize.zero
        let rawPosition = try value(kAXPositionAttribute)
        let rawSize = try value(kAXSizeAttribute)
        // Each pointer is used only during its call, and its type matches the one requested.
        guard unsafe AXValueGetValue(rawPosition, .cgPoint, &position),
            unsafe AXValueGetValue(rawSize, .cgSize, &size)
        else { throw AccessibilityError(code: .failure) }
        return Frame(x: position.x, y: position.y, width: size.width, height: size.height)
    }

    /// Moves a window without changing its size.
    func move(to frame: Frame) throws(AccessibilityError) {
        var position = CGPoint(x: frame.x, y: frame.y)
        // The pointer is used only during the call, and the value is a copy.
        guard let value = unsafe AXValueCreate(.cgPoint, &position) else {
            throw AccessibilityError(code: .failure)
        }
        try set(kAXPositionAttribute, value)
    }

    /// Moves a window and gives it the size of the frame.
    func place(at frame: Frame) throws(AccessibilityError) {
        // macOS limits the size to the display that the window is on, so it moves first. The new
        // size can move it again.
        try move(to: frame)
        var size = CGSize(width: frame.width, height: frame.height)
        // The pointer is used only during the call, and the value is a copy.
        guard let value = unsafe AXValueCreate(.cgSize, &size) else {
            throw AccessibilityError(code: .failure)
        }
        try set(kAXSizeAttribute, value)
        try move(to: frame)
    }

    func makeMain() throws(AccessibilityError) {
        try set(kAXMainAttribute, kCFBooleanTrue)
    }

    func raise() throws(AccessibilityError) {
        try check(AXUIElementPerformAction(raw, kAXRaiseAction as CFString))
    }

    func makeFrontmost() throws(AccessibilityError) {
        try set(kAXFrontmostAttribute, kCFBooleanTrue)
    }

    private func attribute(_ name: String) throws(AccessibilityError) -> CFTypeRef {
        var value: CFTypeRef?
        // The pointer is used only during the call.
        try check(unsafe AXUIElementCopyAttributeValue(raw, name as CFString, &value))
        guard let value else { throw AccessibilityError(code: .noValue) }
        return value
    }

    /// `nil` when the app does not have the attribute.
    private func optional(_ name: String) throws(AccessibilityError) -> CFTypeRef? {
        do {
            return try attribute(name)
        } catch  where error.code == .noValue || error.code == .attributeUnsupported {
            return nil
        }
    }

    private func value(_ name: String) throws(AccessibilityError) -> AXValue {
        let value = try attribute(name)
        guard CFGetTypeID(value) == AXValueGetTypeID() else {
            throw AccessibilityError(code: .failure)
        }
        // The type ID was checked, and `as?` does not work for Core Foundation types.
        // swift-format-ignore: NeverForceUnwrap
        return value as! AXValue
    }

    private func set(_ name: String, _ value: CFTypeRef) throws(AccessibilityError) {
        try check(AXUIElementSetAttributeValue(raw, name as CFString, value))
    }
}

/// Reports changes in one app until it is released.
final class AppObserver {
    private static let appEvents = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification, kAXApplicationHiddenNotification,
        kAXApplicationShownNotification,
    ]
    private static let windowEvents = [
        kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    private let observer: AXObserver
    private let report: () -> Void

    init(pid: pid_t, app: Element, report: @escaping () -> Void) throws(AccessibilityError) {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context = unsafe context else { return }
            // `deinit` removes the source before the observer is released, so it is alive here.
            let owner = unsafe Unmanaged<AppObserver>.fromOpaque(context).takeUnretainedValue()
            // The source belongs to the main run loop.
            MainActor.assumeIsolated { owner.report() }
        }
        try check(unsafe AXObserverCreate(pid, callback, &created))
        guard let created else { throw AccessibilityError(code: .failure) }
        observer = created
        self.report = report
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        for event in Self.appEvents { try watch(event, on: app) }
    }

    isolated deinit {
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    func watch(window: Element) throws(AccessibilityError) {
        for event in Self.windowEvents { try watch(event, on: window) }
    }

    private func watch(_ event: String, on element: Element) throws(AccessibilityError) {
        // The callback explains why the pointer stays valid.
        let context = unsafe Unmanaged.passUnretained(self).toOpaque()
        let code = unsafe AXObserverAddNotification(
            observer, element.raw, event as CFString, context)
        // An app may lack a notification. The full checks cover what it does not report.
        guard code != .notificationAlreadyRegistered, code != .notificationUnsupported else {
            return
        }
        try check(code)
    }
}

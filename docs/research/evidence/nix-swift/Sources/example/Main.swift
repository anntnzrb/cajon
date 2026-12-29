import AppKit
import ApplicationServices
import ExampleCore

struct AccessibilityError: Error {
    let code: AXError
}

func check(_ code: AXError) throws(AccessibilityError) {
    guard code == .success else { throw AccessibilityError(code: code) }
}

func title(of app: AXUIElement) throws(AccessibilityError) -> String? {
    var value: CFTypeRef?
    // The out-pointer lives only for this call.
    try check(unsafe AXUIElementCopyAttributeValue(app, kAXTitleAttribute as CFString, &value))
    return value as? String
}

final class Recorder {
    var counter = Counter()

    func observe(_ app: AXUIElement, pid: pid_t) throws(AccessibilityError) {
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context = unsafe context else { return }
            // `main` keeps the recorder alive, and the source runs on the main run loop.
            let recorder = unsafe Unmanaged<Recorder>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { recorder.counter.record() }
        }
        var created: AXObserver?
        try check(unsafe AXObserverCreate(pid, callback, &created))
        guard let created else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        let context = unsafe Unmanaged.passUnretained(self).toOpaque()
        let name = kAXFocusedWindowChangedNotification as CFString
        try check(unsafe AXObserverAddNotification(created, app, name, context))
    }
}

@main
struct Main {
    static func main() {
        let options = ["AXTrustedCheckOptionPrompt": false] as CFDictionary
        print("trusted:", AXIsProcessTrustedWithOptions(options))
        let app = AXUIElementCreateApplication(getpid())
        let recorder = Recorder()
        do {
            try recorder.observe(app, pid: getpid())
            print(try title(of: app) ?? "no title")
        } catch {
            print("accessibility error", error.code.rawValue)
        }
    }
}

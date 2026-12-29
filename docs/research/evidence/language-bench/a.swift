import ApplicationServices
import Carbon
#if UI
import AppKit
#endif
@main struct Main {
  static func main() {
    #if UI
    _ = NSApplication.shared.setActivationPolicy(.accessory)
    #endif
    let mode = CFRunLoopMode.defaultMode
    var obs: AXObserver?
    AXObserverCreate(getpid(), { _, _, _, _ in }, &obs)
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs!), mode)
    var h: EventHotKeyRef?
    RegisterEventHotKey(80, 0x1B00, EventHotKeyID(signature: 0x776d7072, id: 1), GetApplicationEventTarget(), 0, &h)
    var ctx = CFRunLoopTimerContext()
    let t = CFRunLoopTimerCreate(nil, CFAbsoluteTimeGetCurrent() + 3600, 3600, 0, 0, { _, _ in }, &ctx)
    CFRunLoopAddTimer(CFRunLoopGetMain(), t, mode)
    CFRunLoopRunInMode(mode, 40, false)
  }
}

import AppKit
import ColorSync
setvbuf(stdout, nil, _IOLBF, 0)
let t0 = Date()
func log(_ s: String) { print(String(format: "%7.0f ms  ", Date().timeIntervalSince(t0) * 1000) + s) }
func uuid(_ d: CGDirectDisplayID) -> String {
    guard let u = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() else { return "none" }
    return String((CFUUIDCreateString(nil, u) as String).prefix(13))
}
func r(_ f: CGRect) -> String { "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
func ids(_ online: Bool) -> [CGDirectDisplayID] {
    var a = [CGDirectDisplayID](repeating: 0, count: 16); var n: UInt32 = 0
    _ = online ? CGGetOnlineDisplayList(16, &a, &n) : CGGetActiveDisplayList(16, &a, &n)
    return Array(a.prefix(Int(n)))
}
func displays() {
    log("  active: " + ids(false).map { "#\($0) \(uuid($0)) [\(r(CGDisplayBounds($0)))]" }.joined(separator: " | "))
    log("  online: " + ids(true).map { "#\($0) mirrorOf=\(CGDisplayMirrorsDisplay($0)) hw=\(CGDisplayIsInHWMirrorSet($0))" }.joined(separator: " | "))
    log("  NSScreen: " + NSScreen.screens.map { "\($0.localizedName) x\($0.backingScaleFactor) \(r($0.frame))" }.joined(separator: " | "))
}
var wins: [(String, NSWindow)] = []
func frames() -> String {
    let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
    return wins.map { name, w in
        let i = l.first { $0[kCGWindowNumber as String] as? Int == w.windowNumber }
        let b = i.flatMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
        return "\(name)=\(b.map(r) ?? "?")"
    }.joined(separator: "  ")
}
var last = ""
func watch(_ s: Double) {
    let end = Date() + s
    while Date() < end {
        while let e = app.nextEvent(matching: .any, until: Date() + 0.02, inMode: .default, dequeue: true) { app.sendEvent(e) }
        CATransaction.flush()
        let f = frames(); if f != last { last = f; log("  windows: " + f) }
    }
}
CGDisplayRegisterReconfigurationCallback({ d, f, _ in
    let names: [(UInt32, String)] = [(1,"BEGIN"),(2,"moved"),(4,"setMain"),(8,"setMode"),(16,"add"),(32,"remove"),(256,"enabled"),(512,"disabled"),(1024,"mirror"),(2048,"unmirror"),(4096,"shape")]
    log("  cb #\(d) " + names.filter { f.rawValue & $0.0 != 0 }.map(\.1).joined(separator: "+") + "   " + frames())
}, nil)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil) { _ in log("  notification didChangeScreenParameters") }
func virtual(_ serial: UInt32, _ w: UInt32, _ h: UInt32, hi: Bool = false) -> CGVirtualDisplay? {
    let d = CGVirtualDisplayDescriptor()
    d.vendorID = 0x3456; d.productID = 0x1234; d.serialNum = serial; d.name = "Virtual \(serial)"
    d.maxPixelsWide = 3840; d.maxPixelsHigh = 2160; d.sizeInMillimeters = CGSize(width: 600, height: 340); d.queue = .main
    guard let v = CGVirtualDisplay(descriptor: d) else { return nil }
    let s = CGVirtualDisplaySettings(); s.hiDPI = hi ? 1 : 0
    s.modes = [CGVirtualDisplayMode(width: w, height: h, refreshRate: 60), CGVirtualDisplayMode(width: 1280, height: 720, refreshRate: 60)]
    log("  applySettings=\(v.apply(s)) id=\(v.displayID)")
    return v
}
func configure(_ body: (CGDisplayConfigRef?) -> Void) {
    var c: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&c); body(c)
    log("  complete=\(CGCompleteDisplayConfiguration(c, .forSession).rawValue)")
}
func move(_ n: Int, _ x: Double, _ y: Double) { // top left global coordinates
    let h = NSScreen.screens[0].frame.height
    wins[n].1.setFrameTopLeftPoint(NSPoint(x: x, y: h - y))
}
log("separate Spaces: \(NSScreen.screensHaveSeparateSpaces)"); displays()
let m = CGMainDisplayID(), mb = CGDisplayBounds(m)
for n in ["main", "ext", "parkMain", "parkExt"] {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 300, width: 400, height: 300), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.title = n; w.orderFrontRegardless(); wins.append((n, w))
}
let big = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 700, height: 500), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
big.isReleasedWhenClosed = false; big.orderFrontRegardless(); wins.append(("big", big))
watch(1)
func placeAll(_ v: CGDirectDisplayID) {
    let b = CGDisplayBounds(v), mb = CGDisplayBounds(m)
    move(0, mb.minX + 60, mb.minY + 80); move(1, b.minX + 700, b.minY + 200)
    move(2, mb.minX - 399, mb.maxY - 1); move(3, b.maxX - 1, b.maxY - 1)
    big.setFrame(NSRect(x: b.minX + 40, y: NSScreen.screens[0].frame.height - b.maxY + 30, width: b.width - 100, height: b.height - 100), display: true); watch(1)
}
log("== connect"); var v1 = virtual(1, 1920, 1080); watch(3); displays()
if v1 == nil || ids(false).count < 2 { log("NO VIRTUAL DISPLAY"); exit(1) }
log("== place windows"); placeAll(v1!.displayID)
log("== disconnect"); autoreleasepool { v1 = nil }; watch(4); displays()
log("== reconnect the same"); v1 = virtual(1, 1920, 1080); watch(4); displays()
log("== place, disconnect, move ext while away, reconnect"); placeAll(v1!.displayID)
autoreleasepool { v1 = nil }; watch(3); move(1, 300, 300); watch(1); v1 = virtual(1, 1920, 1080); watch(3); displays()
log("== two identical ones without a serial"); var v2 = virtual(0, 1920, 1080), v3 = virtual(0, 1920, 1080); watch(4); displays()
log("== third gone"); autoreleasepool { v3 = nil }; watch(3); displays()
log("== mirror v2 onto v1"); placeAll(v2!.displayID)
configure { CGConfigureDisplayMirrorOfDisplay($0, v2!.displayID, v1!.displayID) }; watch(3); displays()
log("== unmirror"); configure { CGConfigureDisplayMirrorOfDisplay($0, v2!.displayID, kCGNullDirectDisplay) }; watch(3); displays()
log("== all gone at once"); autoreleasepool { v1 = nil; v2 = nil }; watch(4); displays()

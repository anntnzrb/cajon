// The memory of an app after each part that cajon uses. The item in the menu bar is 1 point wide.
import AppKit

var last = 0.0
func show(_ name: String) {
    var info = rusage_info_v6()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
        }
    }
    let now = Double(info.ri_phys_footprint) / 1_048_576
    print(String(format: "%5.1f MB %+5.1f  ", now, now - last) + name)
    last = now
}
show("start")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
show("NSApplication")
var item: NSStatusItem?
let steps: [(String, () -> Void)] = [
    ("event loop", {}),
    ("empty item in the menu bar", { item = NSStatusBar.system.statusItem(withLength: 1) }),
    ("title of the item", {
        item?.button?.attributedTitle = NSAttributedString(
            string: "3", attributes: [.font: NSFont.menuBarFont(ofSize: 0)])
    }),
    ("every window, 200 times", {
        for _ in 0..<200 {
            autoreleasepool {
                _ = CGWindowListCopyWindowInfo([.optionAll], 0) as? [[CFString: Any]]
            }
        }
    }),
    ("menu with 20 items", {
        let menu = NSMenu()
        for number in 0..<20 { menu.addItem(NSMenuItem(title: "\(number)", action: nil, keyEquivalent: "")) }
        _ = menu.size
    }),
    ("malloc_zone_pressure_relief", { _ = malloc_zone_pressure_relief(nil, 0) }),
]
for (index, step) in steps.enumerated() {
    let time = DispatchTime.now() + 0.5 * Double(index + 1)
    DispatchQueue.main.asyncAfter(deadline: time) { step.1() }
    DispatchQueue.main.asyncAfter(deadline: time + 0.4) {
        show(step.0)
        if index == steps.count - 1 { exit(0) }
    }
}
app.run()

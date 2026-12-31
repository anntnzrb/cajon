// The cost to read the frames of every window, and of only some: windows <number of a window>...
import AppKit

func instructions() -> Double {
    var info = rusage_info_v6()
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
        }
    }
    return Double(info.ri_instructions) / 1e6
}
func measure(_ name: String, _ body: () -> Void) {
    body()
    let (before, start) = (instructions(), Date())
    for _ in 0..<100 { autoreleasepool { body() } }
    let (ms, used) = (-start.timeIntervalSinceNow * 10, (instructions() - before) / 100)
    print(name, String(format: "%.2f ms, %.2f M instructions", ms, used))
}
func frames(_ list: CFArray?) -> [UInt32: CGRect] {
    ((list as? [[CFString: Any]]) ?? []).reduce(into: [:]) { frames, window in
        guard let number = window[kCGWindowNumber] as? UInt32,
            let bounds = window[kCGWindowBounds] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return }
        frames[number] = frame
    }
}
let numbers = CommandLine.arguments.dropFirst().compactMap { UInt32($0) }
var pointers = numbers.map { UnsafeRawPointer(bitPattern: UInt($0)) }
let some = CFArrayCreate(nil, &pointers, pointers.count, nil)!
let every = { CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], 0) }
let few = { CGWindowListCreateDescriptionFromArray(some) }
print("every window: \(frames(every()).count), some: \(frames(few()).count) of \(numbers.count)")
measure("every window:", { _ = frames(every()) })
measure("some windows:", { _ = frames(few()) })

import CajonCore
import Carbon

/// A key with its modifiers.
struct Shortcut: Hashable {
    let key: Int
    let modifiers: Int
    /// The name shown by `doctor`.
    let name: String
}

/// The shortcuts. Edit the table here and rebuild.
enum ShortcutTable {
    static let standard: [(Shortcut, Command)] = {
        let digits = [
            kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
            kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        let workspaces = digits.enumerated().flatMap { number, key -> [(Shortcut, Command)] in
            guard let workspace = Workspace(String(number)) else { return [] }
            return [
                (
                    Shortcut(key: key, modifiers: optionKey, name: "Option+\(number)"),
                    .workspace(workspace)
                ),
                (
                    Shortcut(
                        key: key, modifiers: optionKey | shiftKey, name: "Option+Shift+\(number)"),
                    .send(workspace, nil)
                ),
            ]
        }
        let previous = Shortcut(key: kVK_Tab, modifiers: optionKey, name: "Option+Tab")
        return workspaces + [(previous, .previous)]
    }()
}

/// Registers global shortcuts until it is released. This needs no permission.
@safe final class ShortcutListener {
    private static let signature: OSType = 0x636A_6F6E  // "cjon"

    private let table: [(Shortcut, Command)]
    private let run: (Shortcut, Command) -> Void
    private var keys: [EventHotKeyRef] = unsafe []
    private var handler: EventHandlerRef?
    /// The shortcuts that macOS refused.
    private(set) var failed: [Shortcut] = []

    init(table: [(Shortcut, Command)], run: @escaping (Shortcut, Command) -> Void) {
        self.table = table
        self.run = run
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // `deinit` removes the handler, so the pointer is valid whenever it is called.
        let context = unsafe Unmanaged.passUnretained(self).toOpaque()
        let installed = unsafe InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event = unsafe event, let context = unsafe context else {
                    return OSStatus(eventNotHandledErr)
                }
                var id = EventHotKeyID()
                let status = unsafe GetEventParameter(
                    event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
                    nil, &id)
                guard status == noErr else { return status }
                let owner = unsafe Unmanaged<ShortcutListener>.fromOpaque(context)
                    .takeUnretainedValue()
                let index = Int(id.id)
                // Carbon delivers these events on the main thread.
                MainActor.assumeIsolated { owner.pressed(index) }
                return noErr
            }, 1, &pressed, context, &handler)
        guard installed == noErr else {
            failed = table.map(\.0)
            return
        }
        for (index, entry) in table.enumerated() { register(entry.0, index: index) }
    }

    isolated deinit {
        for unsafe key in unsafe keys { unsafe UnregisterEventHotKey(key) }
        if let handler = unsafe handler { unsafe RemoveEventHandler(handler) }
    }

    private func register(_ shortcut: Shortcut, index: Int) {
        var key: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(index))
        let status = unsafe RegisterEventHotKey(
            UInt32(shortcut.key), UInt32(shortcut.modifiers), id, GetApplicationEventTarget(), 0,
            &key)
        guard status == noErr, let key = unsafe key else {
            failed.append(shortcut)
            return
        }
        unsafe keys.append(key)
    }

    private func pressed(_ index: Int) {
        guard table.indices.contains(index) else { return }
        run(table[index].0, table[index].1)
    }
}

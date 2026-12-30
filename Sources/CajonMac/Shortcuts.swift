import CajonCore
import Carbon

extension Shortcut {
    /// The number of each key in macOS. A test compares the names with `Shortcut.keys`.
    static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
        "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
        "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
        "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
        "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "tab": kVK_Tab, "space": kVK_Space, "return": kVK_Return, "escape": kVK_Escape,
        "delete": kVK_Delete, "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow,
        "down": kVK_DownArrow, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp,
        "pagedown": kVK_PageDown, "minus": kVK_ANSI_Minus, "equal": kVK_ANSI_Equal,
        "leftbracket": kVK_ANSI_LeftBracket, "rightbracket": kVK_ANSI_RightBracket,
        "semicolon": kVK_ANSI_Semicolon, "quote": kVK_ANSI_Quote, "comma": kVK_ANSI_Comma,
        "period": kVK_ANSI_Period, "slash": kVK_ANSI_Slash, "backslash": kVK_ANSI_Backslash,
        "grave": kVK_ANSI_Grave,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
        "f13": kVK_F13, "f14": kVK_F14, "f15": kVK_F15, "f16": kVK_F16, "f17": kVK_F17,
        "f18": kVK_F18, "f19": kVK_F19, "f20": kVK_F20,
    ]

    /// The modifiers as Carbon combines them.
    fileprivate var carbonModifiers: Int {
        modifiers.reduce(0) { flags, modifier in
            switch modifier {
            case .control: flags | controlKey
            case .option: flags | optionKey
            case .shift: flags | shiftKey
            case .command: flags | cmdKey
            }
        }
    }
}

/// Registers global shortcuts until it is released. This needs no permission.
@safe final class ShortcutListener {
    private static let signature: OSType = 0x636A_6F6E  // "cjon"

    private let table: [(Shortcut, Binding)]
    private let run: (Shortcut, Binding) -> Void
    private var keys: [EventHotKeyRef] = unsafe []
    private var handler: EventHandlerRef?
    /// The shortcuts that macOS refused.
    private(set) var failed: [Shortcut] = []

    init(table: [(Shortcut, Binding)], run: @escaping (Shortcut, Binding) -> Void) {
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
        guard let code = Shortcut.keyCodes[shortcut.key] else {
            failed.append(shortcut)
            return
        }
        var key: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(index))
        let status = unsafe RegisterEventHotKey(
            UInt32(code), UInt32(shortcut.carbonModifiers), id, GetApplicationEventTarget(),
            // Otherwise macOS accepts a shortcut of another app, and then both of them act.
            OptionBits(kEventHotKeyExclusive), &key)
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

import AppKit
import Carbon

// MARK: core

struct WindowID: RawRepresentable, Hashable, Encodable { let rawValue: UInt32 }

struct Window: Encodable {
    let id: WindowID
    let appID: String
    let title: String
    var workspace: String
}

enum Failure: String, Error {
    case badCommand = "bad_command"
    case invalidWorkspace = "invalid_workspace"
    case windowNotFound = "window_not_found"
    case noFocusedWindow = "no_focused_window"
    case noPreviousWorkspace = "no_previous_workspace"
}

enum Target { case named(String), previous }

enum Command {
    case open(WindowID, appID: String, title: String)
    case close(WindowID)
    case focused(WindowID)
    case workspace(Target)
    case send(String, window: WindowID?)
    case focus(WindowID)
    case state
}

struct Action: Encodable {
    enum Kind: String, Encodable { case restore, focus, park }
    let `do`: Kind
    let window: WindowID
}

let rules = ["org.mozilla.firefox": "1", "com.brave.Browser": "1", "so.stencil.tern": "2", "net.whatsapp.WhatsApp": "4"]

func workspaceName(_ text: String) throws(Failure) -> String {
    let valid = text.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    guard valid, (1...32).contains(text.utf8.count), text != "previous" else { throw .invalidWorkspace }
    return text
}

func parse(_ line: String) throws(Failure) -> Command {
    let words = line.split(separator: " ", maxSplits: 3).map(String.init)
    func id(_ text: String) throws(Failure) -> WindowID {
        guard let raw = UInt32(text) else { throw .badCommand }
        return WindowID(rawValue: raw)
    }
    switch (words.first, words.count) {
    case ("open", 4): return .open(try id(words[1]), appID: words[2], title: words[3])
    case ("close", 2): return .close(try id(words[1]))
    case ("focused", 2): return .focused(try id(words[1]))
    case ("workspace", 2): return .workspace(words[1] == "previous" ? .previous : .named(try workspaceName(words[1])))
    case ("send", 2): return .send(try workspaceName(words[1]), window: nil)
    case ("send", 4) where words[2] == "--window": return .send(try workspaceName(words[1]), window: try id(words[3]))
    case ("focus", 2): return .focus(try id(words[1]))
    case ("state", 1): return .state
    default: throw .badCommand
    }
}

struct State {
    var windows: [WindowID: Window] = [:]
    var active = "1"
    var previous: String?
    /// Most recently focused first.
    var recent: [WindowID] = []
    var focused: WindowID?

    mutating func apply(_ command: Command) throws(Failure) -> [Action] {
        switch command {
        case .state: return []
        case .open(let id, let appID, let title):
            let workspace = rules[appID] ?? active
            windows[id] = Window(id: id, appID: appID, title: title, workspace: workspace)
            guard workspace == active else { return [Action(do: .park, window: id)] }
            touch(id)
            return []
        case .focused(let id):
            _ = try find(id)
            touch(id)
            return []
        case .close(let id):
            _ = try find(id)
            windows[id] = nil
            recent.removeAll { $0 == id }
            return focused == id ? focusNext() : []
        case .workspace(.named(let name)): return switchTo(name)
        case .workspace(.previous):
            guard let previous else { throw .noPreviousWorkspace }
            return switchTo(previous)
        case .focus(let id):
            let window = try find(id)
            touch(id)
            return window.workspace == active ? [Action(do: .focus, window: id)] : switchTo(window.workspace)
        case .send(let name, let explicit):
            guard let id = explicit ?? focused else { throw .noFocusedWindow }
            let from = try find(id).workspace
            guard from != name else { return [] }
            windows[id]?.workspace = name
            if name == active { return [Action(do: .restore, window: id)] }
            guard from == active else { return [] }
            return (focused == id ? focusNext() : []) + [Action(do: .park, window: id)]
        }
    }

    private func find(_ id: WindowID) throws(Failure) -> Window {
        guard let window = windows[id] else { throw .windowNotFound }
        return window
    }

    private mutating func touch(_ id: WindowID) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        focused = id
    }

    private mutating func focusNext() -> [Action] {
        focused = recent.first { windows[$0]?.workspace == active }
        return focused.map { [Action(do: .focus, window: $0)] } ?? []
    }

    /// Arriving windows come back and take focus before leaving ones are parked.
    private mutating func switchTo(_ name: String) -> [Action] {
        guard name != active else { return [] }
        func ids(in workspace: String) -> [WindowID] {
            windows.values.filter { $0.workspace == workspace }.map(\.id).sorted { $0.rawValue < $1.rawValue }
        }
        let leaving = ids(in: active), arriving = ids(in: name)
        previous = active
        active = name
        return arriving.map { Action(do: .restore, window: $0) } + focusNext() + leaving.map { Action(do: .park, window: $0) }
    }
}

// MARK: JSON

struct WindowView: Encodable {
    let id: WindowID, app_id: String, title: String, workspace: String, parked: Bool, focused: Bool
}

struct StateView: Encodable {
    let active: String, previous: String?, focused: WindowID?, workspaces: [String], windows: [WindowView]
    init(_ state: State) {
        active = state.active
        previous = state.previous
        focused = state.focused
        workspaces = Set(state.windows.values.map(\.workspace) + [state.active]).sorted()
        windows = state.windows.values.sorted { $0.id.rawValue < $1.id.rawValue }.map {
            WindowView(id: $0.id, app_id: $0.appID, title: $0.title, workspace: $0.workspace,
                       parked: $0.workspace != state.active, focused: $0.id == state.focused)
        }
    }
}

struct Reply: Encodable {
    let ok: Bool
    var error: String?
    var actions: [Action]?
    var state: StateView?
}

func reply(to line: String, _ state: inout State) -> Reply {
    do throws(Failure) {
        let actions = try state.apply(parse(line))
        return Reply(ok: true, actions: actions, state: StateView(state))
    } catch {
        return Reply(ok: false, error: error.rawValue)
    }
}

// MARK: macOS

func move(_ window: AXUIElement, to point: CGPoint) -> AXError {
    var point = point
    guard let value = AXValueCreate(.cgPoint, &point) else { return .failure }
    return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
}

/// Wires one app observer, one shortcut and the menu bar text, then runs for `seconds`.
@MainActor func runShell(seconds: Double) {
    NSApplication.shared.setActivationPolicy(.accessory)
    let app = AXUIElementCreateApplication(getpid())
    AXUIElementSetMessagingTimeout(app, 0.25)
    var observer: AXObserver?
    let created = AXObserverCreate(getpid(), { _, _, name, _ in print("event \(name)") }, &observer)
    if let observer {
        AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, nil)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
    var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in print("shortcut"); return noErr }, 1, &pressed, nil, nil)
    var key: EventHotKeyRef?
    let registered = RegisterEventHotKey(UInt32(kVK_F19), UInt32(cmdKey | optionKey | controlKey | shiftKey),
                                         EventHotKeyID(signature: 0x636a_6f6e, id: 1), GetApplicationEventTarget(), 0, &key)
    print("observer \(created.rawValue) shortcut \(registered) move \(move(app, to: .zero).rawValue)")
    CFRunLoopRunInMode(.defaultMode, seconds, false)
}

@main struct Main {
    static func main() throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--shell" {
            return runShell(seconds: Double(CommandLine.arguments[2]) ?? 1)
        }
        let encoder = JSONEncoder()
        var state = State()
        while let line = readLine() {
            print(String(decoding: try encoder.encode(reply(to: line, &state)), as: UTF8.self))
        }
    }
}

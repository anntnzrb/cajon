/// Something that macOS reported.
public enum Event: Equatable, Sendable {
    /// A window appeared. A known workspace, such as a saved one, wins over the rules.
    case opened(WindowID, appID: String, in: Workspace?)
    case closed(WindowID)
    /// A window was minimized, or its app was hidden.
    case hidden(WindowID)
    /// A window entered native fullscreen, which has a Space of its own.
    case enteredFullscreen(WindowID)
    /// A window is no longer set aside. A tab can come back in the workspace of another tab.
    case returned(WindowID, in: Workspace?)
    case focused(WindowID)
}

/// Something that a person or an agent asked for.
public enum Command: Equatable, Sendable {
    /// Make a workspace active.
    case workspace(Workspace)
    /// Return to the workspace that was active before this one.
    case previous
    /// Assign a window, or the focused one, to a workspace.
    case send(Workspace, WindowID?)
    /// Give a window the keyboard, switching to its workspace if needed.
    case focus(WindowID)
}

/// Something that the manager must do in macOS, in the order given.
public enum Action: Equatable, Sendable {
    /// Return a parked window to its saved frame.
    case restore(WindowID)
    /// Give a window the keyboard.
    case focus(WindowID)
    /// Move a window almost off screen.
    case park(WindowID)
}

/// Why a command was refused. A refused command changes nothing.
public enum CommandError: String, Error, CaseIterable, Sendable {
    case noFocusedWindow = "no_focused_window"
    case noPreviousWorkspace = "no_previous_workspace"
    case windowNotFound = "window_not_found"
}

/// Which window belongs to which workspace, and what follows from each event and command.
///
/// It decides and never acts: it returns the actions for the caller to perform.
public struct State: Equatable, Sendable {
    /// Every tracked window.
    public private(set) var windows: [WindowID: Window] = [:]
    /// The workspace on screen.
    public private(set) var active: Workspace
    /// The workspace that was active before this one.
    public private(set) var previous: Workspace?
    /// The window that has the keyboard.
    public private(set) var focused: WindowID?
    /// Every tracked window, most recently focused first.
    public private(set) var focusOrder: [WindowID] = []

    /// Starts without windows.
    public init(active: Workspace, previous: Workspace? = nil) {
        self.active = active
        self.previous = previous == active ? nil : previous
    }

    /// Whether the window belongs on screen now. False for a window that is set aside.
    public func isVisible(_ id: WindowID) -> Bool {
        isPlaced(id, in: active)
    }

    /// Records what macOS reported.
    public mutating func handle(_ event: Event, rules: [String: Workspace]) -> [Action] {
        switch event {
        case .opened(let id, let appID, let known):
            // macOS can report a window twice. The first report wins.
            guard windows[id] == nil else { return [] }
            let workspace = known ?? rules[appID.lowercased()] ?? active
            windows[id] = Window(appID: appID, workspace: workspace)
            focusOrder.append(id)
            return workspace == active ? [] : [.park(id)]
        case .closed(let id):
            guard windows.removeValue(forKey: id) != nil else { return [] }
            focusOrder.removeAll { $0 == id }
            return focused == id ? focusMostRecent() : []
        case .hidden(let id):
            windows[id]?.isSetAside = true
            return focused == id ? focusMostRecent() : []
        case .enteredFullscreen(let id):
            // Focusing another window here would pull the user out of fullscreen.
            windows[id]?.isSetAside = true
            return []
        case .returned(let id, let known):
            guard let window = windows[id], window.isSetAside else { return [] }
            windows[id]?.isSetAside = false
            windows[id]?.workspace = known ?? window.workspace
            guard !isVisible(id) else { return [] }
            // It left fullscreen after it was sent away, so the keyboard cannot stay in it.
            return (focused == id ? focusMostRecent() : []) + [.park(id)]
        case .focused(let id):
            guard let window = windows[id] else { return [] }
            markFocused(id)
            // The Dock or Command + Tab can focus a parked window.
            guard window.workspace != active, !window.isSetAside else { return [] }
            return activate(window.workspace)
        }
    }

    /// Carries out a command.
    public mutating func perform(_ command: Command) throws(CommandError) -> [Action] {
        switch command {
        case .workspace(let workspace):
            return activate(workspace)
        case .previous:
            guard let previous else { throw .noPreviousWorkspace }
            return activate(previous)
        case .focus(let id):
            guard let window = windows[id] else { throw .windowNotFound }
            // macOS says whether a window that is set aside takes the keyboard.
            guard !window.isSetAside else { return [.focus(id)] }
            markFocused(id)
            guard window.workspace != active else { return [.focus(id)] }
            return activate(window.workspace)
        case .send(let workspace, let explicit):
            guard let id = explicit ?? focused else { throw .noFocusedWindow }
            guard let origin = windows[id]?.workspace else { throw .windowNotFound }
            guard origin != workspace else { return [] }
            let wasVisible = isVisible(id)
            windows[id]?.workspace = workspace
            if isVisible(id) { return [.restore(id)] }
            guard wasVisible else { return [] }
            return (focused == id ? focusMostRecent() : []) + [.park(id)]
        }
    }

    /// Brings windows in and focuses one before parking the rest, so the screen is never empty
    /// on the way.
    private mutating func activate(_ workspace: Workspace) -> [Action] {
        guard workspace != active else { return [] }
        let leaving = focusOrder.filter { isPlaced($0, in: active) }
        let arriving = focusOrder.filter { isPlaced($0, in: workspace) }
        previous = active
        active = workspace
        return arriving.map(Action.restore) + focusMostRecent() + leaving.map(Action.park)
    }

    private mutating func focusMostRecent() -> [Action] {
        focused = focusOrder.first(where: isVisible)
        return focused.map { [.focus($0)] } ?? []
    }

    private mutating func markFocused(_ id: WindowID) {
        focusOrder.removeAll { $0 == id }
        focusOrder.insert(id, at: 0)
        focused = id
    }

    private func isPlaced(_ id: WindowID, in workspace: Workspace) -> Bool {
        guard let window = windows[id] else { return false }
        return window.workspace == workspace && !window.isSetAside
    }
}

/// Something that macOS reported.
public enum Event: Equatable, Sendable {
    /// A window appeared on a display, by its place in the layout. A known workspace, such as a
    /// saved one, wins over the rules.
    case opened(WindowID, appID: String, in: Workspace?, on: Int? = nil)
    case closed(WindowID)
    /// A window was minimized, or its app was hidden.
    case hidden(WindowID)
    /// A window entered native fullscreen, which has a Space of its own.
    case enteredFullscreen(WindowID)
    /// A window is no longer set aside. A tab can come back in the workspace of another tab.
    case returned(WindowID, in: Workspace?)
    case focused(WindowID)
    /// A person dragged a window to a display, by its place in the layout.
    case dragged(WindowID, to: Int)
    /// This many displays are connected now.
    case displaysChanged(Int)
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
    /// Move a window that stays visible to the display of its workspace.
    case move(WindowID)
    /// Take the keyboard from every window, because the active workspace has none.
    case releaseKeyboard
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
    /// The workspace with the keyboard. It is always on a display.
    public private(set) var active: Workspace
    /// The workspace on each display, the main one first.
    ///
    /// Only the main display changes its workspace. Each other one keeps its own.
    public private(set) var shown: [Workspace]
    /// The workspace that was active before this one.
    public private(set) var previous: Workspace?
    /// The window that has the keyboard.
    public private(set) var focused: WindowID?
    /// Every tracked window, most recently focused first.
    public private(set) var focusOrder: [WindowID] = []

    /// Starts without windows. `main` is the workspace of the main display, if it is another one.
    public init(
        active: Workspace, previous: Workspace? = nil, main: Workspace? = nil, displays: Int = 1
    ) {
        self.active = active
        self.previous = previous == active ? nil : previous
        shown = [main ?? active]
        show(on: displays)
    }

    /// Whether the window belongs on screen now. False for a window that is set aside.
    public func isVisible(_ id: WindowID) -> Bool {
        guard let window = windows[id] else { return false }
        return shown.contains(window.workspace) && !window.isSetAside
    }

    /// The display that shows a workspace, or that would show it, by its place in the layout.
    public func display(of workspace: Workspace) -> Int {
        shown.firstIndex(of: workspace) ?? 0
    }

    /// Records what macOS reported.
    public mutating func handle(_ event: Event, rules: [String: Workspace]) -> [Action] {
        switch event {
        case .opened(let id, let appID, let known, let display):
            // macOS can report a window twice. The first report wins.
            guard windows[id] == nil else { return [] }
            let here = display.flatMap { shown.indices.contains($0) ? shown[$0] : nil }
            let workspace = known ?? rules[appID.lowercased()] ?? here ?? active
            windows[id] = Window(appID: appID, workspace: workspace)
            focusOrder.append(id)
            guard isVisible(id) else { return [.park(id)] }
            return workspace == here ?? workspace ? [] : [.move(id)]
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
            guard !isVisible(id) else {
                // It has the keyboard already, on another display.
                (previous, active) = (active, window.workspace)
                return []
            }
            return activate(window.workspace)
        case .dragged(let id, let display):
            guard isVisible(id), shown.indices.contains(display) else { return [] }
            windows[id]?.workspace = shown[display]
            if focused == id, active != shown[display] {
                (previous, active) = (active, shown[display])
            }
            return []
        case .displaysChanged(let count):
            // Without any display, macOS only sleeps.
            guard count > 0, count != shown.count else { return [] }
            let before = focusOrder.filter(isVisible)
            show(on: count)
            let after = focusOrder.filter(isVisible)
            return after.filter { !before.contains($0) }.map(Action.restore)
                + before.filter { !after.contains($0) }.map(Action.park)
        }
    }

    /// Gives each display its workspace. The active one stays on a display.
    private mutating func show(on displays: Int) {
        let others = Workspace.ofOtherDisplays(displays - 1)
        var main = shown[0]
        // Its display is gone, and the person works in it.
        if active != main, !others.contains(active) { main = active }
        // Another display shows it now.
        if others.contains(main) {
            let recent = [previous] + focusOrder.map { windows[$0]?.workspace }
            main = recent.compactMap(\.self).first { !others.contains($0) } ?? .first
        }
        shown = [main] + others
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
            guard wasVisible else { return isVisible(id) ? [.restore(id)] : [] }
            let next = focused == id ? focusMostRecent() : []
            guard isVisible(id) else { return next + [.park(id)] }
            return next + [.move(id)] + (focused == nil ? [.releaseKeyboard] : [])
        }
    }

    /// Brings windows in and focuses one before parking the rest, so the screen is never empty
    /// on the way.
    private mutating func activate(_ workspace: Workspace) -> [Action] {
        guard workspace != active else { return [] }
        previous = active
        active = workspace
        guard !shown.contains(workspace) else { return moveFocus() }
        let leaving = focusOrder.filter { isPlaced($0, in: shown[0]) }
        let arriving = focusOrder.filter { isPlaced($0, in: workspace) }
        shown[0] = workspace
        return arriving.map(Action.restore) + moveFocus() + leaving.map(Action.park)
    }

    /// Without a window in the active workspace, one on another display would keep the keyboard.
    private mutating func moveFocus() -> [Action] {
        let last = focused
        let focus = focusMostRecent()
        return focus.isEmpty && last.map(isVisible) ?? false ? [.releaseKeyboard] : focus
    }

    private mutating func focusMostRecent() -> [Action] {
        focused = focusOrder.first { isPlaced($0, in: active) }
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

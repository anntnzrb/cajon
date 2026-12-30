import CajonCore

/// What the menu shows. It only decides, so a test needs no menu bar.
struct MenuContent: Equatable {
    /// One workspace, or one place to send a window to.
    struct Row: Equatable {
        enum Mark {
            /// It has the keyboard.
            case active
            /// Another display shows it.
            case visible
            case none
        }

        let workspace: Workspace
        /// The apps with a window in it, the most recently used first.
        let apps: [String]
        let mark: Mark
        /// The shortcut that does the same.
        let shortcut: Shortcut?

        /// The name, and as many apps as fit.
        var title: String {
            let shown = apps.prefix(Self.limit).joined(separator: ", ")
            let rest = apps.count > Self.limit ? ", +\(apps.count - Self.limit)" : ""
            return workspace.name + (apps.isEmpty ? "" : " – \(shown)\(rest)")
        }

        private static let limit = 3
    }

    /// The workspaces of one display.
    struct Section: Equatable {
        /// The name of the display. `nil` when there is only one.
        let title: String?
        let rows: [Row]
    }

    let sections: [Section]
    /// Where the focused window can go. Empty when no window has the keyboard.
    let destinations: [Row]

    /// - Parameters:
    ///   - displays: The name of each display, the main one first.
    ///   - app: The name of the app of a window.
    init(
        state: State, shortcuts: [Shortcut: Binding], displays: [String],
        app: (WindowID) -> String?
    ) {
        // Two shortcuts can do the same, so the choice must not depend on the order.
        let table = shortcuts.sorted { $0.key.name < $1.key.name }
        func shortcut(_ command: Command) -> Shortcut? {
            table.first { $0.value == .command(command) }?.key
        }

        // An empty workspace is worth a row when it has a shortcut, because it is a known place.
        let bound = table.compactMap { entry -> Workspace? in
            if case .command(.workspace(let workspace)) = entry.value { workspace } else { nil }
        }
        let workspaces = Set(state.windows.values.map(\.workspace) + state.shown + bound).sorted()

        func apps(_ workspace: Workspace) -> [String] {
            state.focusOrder.filter { state.windows[$0]?.workspace == workspace }
                .compactMap(app)
                .reduce(into: []) { names, name in
                    if !names.contains(name) { names.append(name) }
                }
        }
        func rows(_ workspaces: [Workspace], _ command: (Workspace) -> Command) -> [Row] {
            workspaces.map { workspace in
                Row(
                    workspace: workspace, apps: apps(workspace),
                    mark: workspace == state.active
                        ? .active : state.shown.contains(workspace) ? .visible : .none,
                    shortcut: shortcut(command(workspace)))
            }
        }
        sections = state.shown.indices.map { display in
            Section(
                title: state.shown.count > 1 && displays.indices.contains(display)
                    ? displays[display] : nil,
                rows: rows(workspaces.filter { state.display(of: $0) == display }) {
                    .workspace($0)
                })
        }
        let origin = state.focused.flatMap { state.windows[$0]?.workspace }
        destinations =
            origin == nil ? [] : rows(workspaces.filter { $0 != origin }) { .send($0, nil) }
    }
}

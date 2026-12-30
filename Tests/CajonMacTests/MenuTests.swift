import CajonCore
import Testing

@testable import CajonMac

struct MenuTests {
    private let shortcuts = Settings.standard.shortcuts

    private func window(_ number: UInt32) -> WindowID { WindowID(rawValue: number) }

    /// Workspace 3 on the main display with two windows of one app, 10 on the other display, and
    /// one window parked in `web`.
    private func example() throws -> State {
        let three = try #require(Workspace("3"))
        var state = State(active: three, displays: 2)
        for (id, name) in [(1, "3"), (2, "3"), (3, "10"), (4, "web")] {
            _ = state.handle(
                .opened(window(UInt32(id)), appID: "app", in: Workspace(name)), rules: [:])
        }
        _ = state.handle(.focused(window(1)), rules: [:])
        return state
    }

    private func content(_ state: State, displays: [String] = ["Monitor", "Laptop"])
        -> MenuContent
    {
        let apps: [WindowID: String] = [
            window(1): "Mail", window(2): "Mail", window(3): "Chat", window(4): "Firefox",
        ]
        return MenuContent(state: state, shortcuts: shortcuts, displays: displays) { apps[$0] }
    }

    @Test func theWorkspacesAreGroupedByDisplay() throws {
        let content = content(try example())
        #expect(content.sections.map(\.title) == ["Monitor", "Laptop"])
        #expect(
            content.sections.map { $0.rows.map(\.title) } == [
                ["0", "1", "2", "3 – Mail", "4", "5", "6", "7", "8", "9", "web – Firefox"],
                ["10 – Chat"],
            ])
        let rows = content.sections.flatMap(\.rows)
        #expect(rows.filter { $0.mark == .active }.map(\.workspace.name) == ["3"])
        #expect(rows.filter { $0.mark == .visible }.map(\.workspace.name) == ["10"])
    }

    @Test func aRowHasItsShortcut() throws {
        let content = content(try example())
        let rows = content.sections.flatMap(\.rows)
        #expect(rows.first?.shortcut?.name == "option+0")
        #expect(rows.first { $0.workspace.name == "10" }?.shortcut?.name == "option+minus")
        #expect(rows.first { $0.workspace.name == "web" }?.shortcut == nil)
        #expect(content.destinations.first?.shortcut?.name == "option+shift+0")
    }

    @Test func theFocusedWindowCannotGoWhereItIs() throws {
        var state = try example()
        #expect(!content(state).destinations.map(\.workspace.name).contains("3"))
        _ = try state.perform(.workspace(#require(Workspace("5"))))
        #expect(content(state).destinations.isEmpty)
    }

    @Test func oneDisplayNeedsNoName() throws {
        var state = try example()
        _ = state.handle(.displaysChanged(1), rules: [:])
        let sections = content(state, displays: ["Laptop"]).sections
        #expect(sections.map(\.title) == [nil])
        #expect(sections.first?.rows.map(\.workspace.name).contains("10") == true)
    }

    @Test func manyAppsAreCounted() throws {
        let row = MenuContent.Row(
            workspace: try #require(Workspace("1")), apps: ["A", "B", "C", "D", "E"], mark: .none,
            shortcut: nil)
        #expect(row.title == "1 – A, B, C, +2")
    }
}

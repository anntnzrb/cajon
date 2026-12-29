import Testing

@testable import CajonCore

private let one = Workspace(known: "1")
private let two = Workspace(known: "2")
private let web = Workspace(known: "web")
private let rules = ["terminal": two]

private let first = WindowID(rawValue: 1)
private let second = WindowID(rawValue: 2)
private let terminal = WindowID(rawValue: 3)

/// Workspace 1 with `second` focused, and `terminal` parked in workspace 2 by its rule.
private func example() -> State {
    var state = State(active: one)
    for (id, app) in [(first, "notes"), (second, "mail"), (terminal, "terminal")] {
        _ = state.handle(.opened(id, appID: app, in: nil), rules: rules)
    }
    _ = state.handle(.focused(second), rules: rules)
    return state
}

struct StateTests {
    @Test func aRuleParksANewWindowWithoutSwitching() {
        var state = State(active: one)
        #expect(
            state.handle(.opened(terminal, appID: "terminal", in: nil), rules: rules) == [
                .park(terminal)
            ])
        #expect(state.active == one)
        #expect(state.focused == nil)
    }

    @Test func aWindowWithoutARuleJoinsTheActiveWorkspace() {
        var state = State(active: web)
        #expect(state.handle(.opened(first, appID: "notes", in: nil), rules: rules).isEmpty)
        #expect(state.windows[first]?.workspace == web)
    }

    @Test func aRepeatedReportDoesNotUndoASend() throws {
        var state = example()
        _ = try state.perform(.send(web, terminal))
        #expect(state.handle(.opened(terminal, appID: "terminal", in: nil), rules: rules).isEmpty)
        #expect(state.windows[terminal]?.workspace == web)
    }

    @Test func switchingRestoresAndFocusesBeforeParking() throws {
        var state = example()
        let actions = try state.perform(.workspace(two))
        #expect(
            actions == [.restore(terminal), .focus(terminal), .park(second), .park(first)])
        #expect(state.previous == one)
    }

    @Test func switchingToTheActiveWorkspaceDoesNothing() throws {
        var state = example()
        let before = state
        #expect(try state.perform(.workspace(one)).isEmpty)
        #expect(state == before)
    }

    @Test func previousReturnsAndFocusesTheLastWindowUsed() throws {
        var state = example()
        _ = try state.perform(.workspace(two))
        let actions = try state.perform(.previous)
        #expect(actions.contains(.focus(second)))
        #expect(state.active == one)
        #expect(state.previous == two)
    }

    @Test func anEmptyWorkspaceHasNoFocus() throws {
        var state = example()
        #expect(try state.perform(.workspace(web)) == [.park(second), .park(first)])
        #expect(state.focused == nil)
    }

    @Test func sendingTheFocusedWindowFocusesTheNextOneAndStays() throws {
        var state = example()
        #expect(try state.perform(.send(two, nil)) == [.focus(first), .park(second)])
        #expect(state.active == one)
    }

    @Test func sendingAnotherWindowKeepsTheFocus() throws {
        var state = example()
        #expect(try state.perform(.send(one, terminal)) == [.restore(terminal)])
        #expect(state.focused == second)
    }

    @Test func focusingAParkedWindowSwitchesToIt() throws {
        var byCommand = example()
        var byDock = example()
        #expect(try byCommand.perform(.focus(terminal)).contains(.focus(terminal)))
        #expect(byDock.handle(.focused(terminal), rules: rules).contains(.focus(terminal)))
        #expect(byCommand.active == two)
        #expect(byDock == byCommand)
    }

    @Test func closingTheFocusedWindowFocusesTheNextOne() {
        var state = example()
        #expect(state.handle(.closed(second), rules: rules) == [.focus(first)])
    }

    @Test(arguments: [
        (Command.previous, CommandError.noPreviousWorkspace),
        (.send(two, nil), .noFocusedWindow),
        (.send(two, first), .windowNotFound),
        (.focus(first), .windowNotFound),
    ])
    func refusesACommandWithoutChanges(_ command: Command, _ error: CommandError) {
        var state = State(active: one)
        #expect(throws: error) { try state.perform(command) }
        #expect(state == State(active: one))
    }

    @Test func aSavedWorkspaceWinsOverTheRules() {
        var state = State(active: one)
        #expect(state.handle(.opened(terminal, appID: "terminal", in: one), rules: rules).isEmpty)
        #expect(state.windows[terminal]?.workspace == one)
    }

    @Test func hidingTheFocusedWindowFocusesTheNextOne() {
        var state = example()
        #expect(state.handle(.hidden(second), rules: rules) == [.focus(first)])
    }

    @Test func fullscreenKeepsTheFocusAndIsNeverParked() throws {
        var state = example()
        #expect(state.handle(.enteredFullscreen(second), rules: rules).isEmpty)
        #expect(state.focused == second)
        #expect(try state.perform(.workspace(web)) == [.park(first)])
    }

    @Test func aWindowThatReturnsToAnotherWorkspaceIsParked() throws {
        var state = example()
        _ = state.handle(.hidden(second), rules: rules)
        _ = try state.perform(.workspace(web))
        #expect(state.handle(.returned(second, in: nil), rules: rules) == [.park(second)])
    }

    @Test func aWindowSentAwayInFullscreenGivesUpTheKeyboardWhenItLeavesIt() throws {
        var state = example()
        _ = state.handle(.enteredFullscreen(second), rules: rules)
        _ = try state.perform(.send(two, nil))
        let actions = state.handle(.returned(second, in: nil), rules: rules)
        #expect(actions == [.focus(first), .park(second)])
        #expect(state.focused == first)
    }

    @Test func askingForAMinimizedWindowDoesNotMakeItTheOneToSend() throws {
        var state = example()
        _ = state.handle(.hidden(first), rules: rules)
        #expect(try state.perform(.focus(first)) == [.focus(first)])
        #expect(state.focused == second)
    }

    @Test func aRuleIgnoresTheCaseOfTheApp() {
        var state = State(active: one)
        _ = state.handle(.opened(terminal, appID: "Terminal", in: nil), rules: rules)
        #expect(state.windows[terminal]?.workspace == two)
        #expect(AppID("net.Test.App") == AppID("net.test.app"))
    }
}

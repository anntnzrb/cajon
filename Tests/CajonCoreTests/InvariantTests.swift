import Testing

@testable import CajonCore

/// A repeatable source of random numbers (SplitMix64), because the system one has no seed.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// What macOS would show if it obeyed every action.
private struct Screen {
    var visible: Set<WindowID> = []
    var focused: WindowID?

    mutating func apply(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .restore(let id):
                #expect(visible.insert(id).inserted, "restored a window that was not parked")
            case .focus(let id):
                #expect(visible.contains(id), "focused a parked window")
                focused = id
            case .park(let id):
                #expect(visible.remove(id) != nil, "parked a window that was already parked")
                if focused == id { focused = nil }
            case .move(let id):
                #expect(visible.contains(id), "moved a parked window")
            case .releaseKeyboard:
                focused = nil
            }
        }
    }
}

struct InvariantTests {
    /// Compares the state with a simulated screen after each of 2,000 random steps.
    @Test(arguments: 1...50)
    func theScreenAlwaysMatchesTheState(seed: UInt64) throws {
        var random = SeededGenerator(state: seed)
        let workspaces = ["0", "1", "2", "10", "11"].compactMap { Workspace($0) }
        let start = try #require(workspaces.first)
        let rules = ["a": workspaces[1], "b": workspaces[2]]
        var state = State(active: start)
        var screen = Screen()

        for step in 0..<2_000 {
            let id = WindowID(rawValue: .random(in: 0..<12, using: &random))
            let workspace = workspaces.randomElement(using: &random) ?? start
            let before = state

            switch Int.random(in: 0..<11, using: &random) {
            case 0:
                let appID = ["a", "b", "c"].randomElement(using: &random) ?? "c"
                if state.windows[id] == nil { screen.visible.insert(id) }
                let display =
                    Bool.random(using: &random) ? Int.random(in: 0..<3, using: &random) : nil
                screen.apply(
                    state.handle(.opened(id, appID: appID, in: nil, on: display), rules: rules))
            case 1:
                screen.visible.remove(id)
                if screen.focused == id { screen.focused = nil }
                screen.apply(state.handle(.closed(id), rules: rules))
            case 2:
                // macOS moves the focus first, and only then reports it.
                guard state.windows[id]?.isSetAside != true else { continue }
                let actions = state.handle(.focused(id), rules: rules)
                if state.windows[id] != nil { screen.focused = id }
                screen.apply(actions)
            case 7:
                // Only a window on screen can be minimized.
                guard state.isVisible(id) else { continue }
                screen.visible.remove(id)
                if screen.focused == id { screen.focused = nil }
                screen.apply(state.handle(.hidden(id), rules: rules))
            case 8:
                guard state.windows[id]?.isSetAside == true else { continue }
                screen.visible.insert(id)
                screen.apply(state.handle(.returned(id, in: nil), rules: rules))
            case 9:
                let count = Int.random(in: 0..<4, using: &random)
                screen.apply(state.handle(.displaysChanged(count), rules: rules))
                try #require(state.shown.count == (count == 0 ? before.shown.count : count))
            case 10:
                let display = Int.random(in: 0..<3, using: &random)
                screen.apply(state.handle(.dragged(id, to: display), rules: rules))
            case let choice:
                let command: Command =
                    switch choice {
                    case 3: .workspace(workspace)
                    case 4: .previous
                    case 5: .send(workspace, Bool.random(using: &random) ? id : nil)
                    default: .focus(id)
                    }
                if case .focus = command, state.windows[id]?.isSetAside == true { continue }
                do {
                    screen.apply(try state.perform(command))
                } catch {
                    #expect(state == before, "a refused command changed the state")
                }
            }

            let expected = Set(state.windows.keys.filter(state.isVisible))
            try #require(screen.visible == expected, "seed \(seed), step \(step)")
            try #require(screen.focused == state.focused, "seed \(seed), step \(step)")
            try #require(state.previous != state.active, "seed \(seed), step \(step)")
            try #require(state.shown.contains(state.active), "seed \(seed), step \(step)")
            try #require(Set(state.shown).count == state.shown.count, "seed \(seed), step \(step)")
            if let focused = state.focused, state.windows[focused]?.isSetAside == false {
                try #require(
                    state.windows[focused]?.workspace == state.active, "seed \(seed), step \(step)")
            }
            if state.active != before.active {
                let active = expected.filter { state.windows[$0]?.workspace == state.active }
                try #require(
                    (state.focused == nil) == active.isEmpty, "seed \(seed), step \(step)")
            }
        }
    }
}

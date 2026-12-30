import Foundation
import Testing

@testable import CajonMac

struct UpdatesTests {
    private let day = Duration.seconds(86_400)
    private let hour = Duration.seconds(3_600)

    /// A release server that answers when the test says so.
    private final class Fake {
        private(set) var calls = 0
        private var pending: CheckedContinuation<String, any Error>?

        var isWaiting: Bool { pending != nil }

        func ask() async throws -> String {
            calls += 1
            return try await withCheckedThrowingContinuation { continuation in
                pending = continuation
            }
        }

        func answer(_ tag: String) {
            let continuation = pending
            pending = nil
            continuation?.resume(returning: tag)
        }

        func fail() {
            let continuation = pending
            pending = nil
            continuation?.resume(throwing: Offline())
        }
    }

    private struct Offline: Error {}

    /// Lets the tasks of `Updates` run until `condition` holds.
    private func settle(until condition: () -> Bool) async {
        var remaining = 10_000
        while !condition(), remaining > 0 {
            remaining -= 1
            await Task.yield()
        }
        if !condition() { Issue.record("a task did not finish") }
    }

    @Test(arguments: [
        ("v0.3.0", "0.2.0", "0.3.0"),
        ("0.3.0", "0.2.0", "0.3.0"),
        ("v0.10.0", "0.9.0", "0.10.0"),
        ("v1.0.0", "0.99.99", "1.0.0"),
        ("v2.0.0", "1.99.99", "2.0.0"),
        ("v0.2.1", "0.2.0", "0.2.1"),
        ("v01.02.003", "1.2.2", "1.2.3"),
        ("v999999999999999999.0.0", "1.0.0", "999999999999999999.0.0"),
        ("v1.2.3", "1.2.3", nil),
        ("v1.2.2", "1.2.3", nil),
        ("v0.9.0", "0.10.0", nil),
        ("v1.2.3-beta", "1.2.2", nil),
        ("v1.2.3+build", "1.2.2", nil),
        ("v1.2", "1.2.2", nil),
        ("v1.2.3.4", "1.2.2", nil),
        ("v1.2.3 ", "1.2.2", nil),
        (" v1.2.3", "1.2.2", nil),
        ("V1.2.3", "1.2.2", nil),
        ("vv1.2.3", "1.2.2", nil),
        ("1.2.", "1.2.2", nil),
        (".1.2.3", "1.2.2", nil),
        ("1..3", "1.2.2", nil),
        ("v-1.2.3", "1.2.2", nil),
        ("v+1.2.3", "1.2.2", nil),
        ("", "1.2.2", nil),
        ("v", "1.2.2", nil),
        ("v1.2.3\u{0}", "1.2.2", nil),
        ("v1.2.3\n", "1.2.2", nil),
        ("\u{1B}[31mv1.2.3", "1.2.2", nil),
        ("v1.2.\u{202E}3", "1.2.2", nil),
        ("v١.٢.٣", "1.2.2", nil),
        ("v999999999999999999999999999999999999.0.0", "1.2.2", nil),
        ("v1.999999999999999999999999999999999999.0", "1.2.2", nil),
        ("v1.2.999999999999999999999999999999999999", "1.2.2", nil),
        ("v" + String(repeating: "9", count: 400) + ".0.0", "1.2.2", nil),
        ("v1.2.3", "dev", nil),
        ("v1.2.3", "1.2", nil),
    ])
    func newerComparesNumbers(tag: String, current: String, expected: String?) {
        #expect(Updates.newer(tag, than: current) == expected)
    }

    @Test func theFirstAskWaitsThirtySeconds() async {
        let before = ContinuousClock.now
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        updates.checkIfDue(isAllowed: true, now: before.advanced(by: .seconds(29.999)))
        await Task.yield()
        #expect(fake.calls == 0)

        updates.checkIfDue(isAllowed: true, now: after.advanced(by: .seconds(30)))
        await settle { fake.isWaiting }
        #expect(fake.calls == 1)
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }
    }

    @Test func itAsksOnceADay() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        updates.checkIfDue(isAllowed: true, now: first)
        await settle { fake.isWaiting }
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }

        updates.checkIfDue(isAllowed: true, now: first.advanced(by: day - .seconds(1)))
        await Task.yield()
        #expect(fake.calls == 1)

        updates.checkIfDue(isAllowed: true, now: first.advanced(by: day))
        await settle { fake.isWaiting }
        #expect(fake.calls == 2)
        fake.answer("v0.4.0")
        await settle { updates.newer == "0.4.0" }
    }

    @Test func aFailureIsRetriedAfterAnHour() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        updates.checkIfDue(isAllowed: true, now: first)
        await settle { fake.isWaiting }
        fake.fail()
        // Let the failure reach `Updates`.
        await Task.yield()

        updates.checkIfDue(isAllowed: true, now: first.advanced(by: hour - .seconds(1)))
        await Task.yield()
        #expect(fake.calls == 1)

        for _ in 0..<10_000 where !fake.isWaiting {
            updates.checkIfDue(isAllowed: true, now: first.advanced(by: hour))
            await Task.yield()
        }
        #expect(fake.calls == 2)
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }
    }

    @Test func notAllowedNeverAsksAndForgets() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        let later = first.advanced(by: .seconds(86_400 * 3))
        updates.checkIfDue(isAllowed: false, now: first)
        updates.checkIfDue(isAllowed: false, now: later)
        await Task.yield()
        #expect(fake.calls == 0)
        #expect(updates.newer == nil)

        updates.checkIfDue(isAllowed: true, now: later)
        await settle { fake.isWaiting }
        #expect(fake.calls == 1)
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }

        updates.checkIfDue(isAllowed: false, now: later.advanced(by: .seconds(1)))
        #expect(updates.newer == nil)
        await Task.yield()
        #expect(fake.calls == 1)
    }

    @Test func anAnswerAfterNotAllowedIsDropped() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        updates.checkIfDue(isAllowed: true, now: first)
        await settle { fake.isWaiting }
        #expect(fake.calls == 1)

        // Asking is turned off, and on again, while the request is in flight.
        updates.checkIfDue(isAllowed: false, now: first.advanced(by: .seconds(1)))
        updates.checkIfDue(isAllowed: true, now: first.advanced(by: .seconds(2)))
        #expect(fake.calls == 1)

        fake.answer("v0.3.0")
        // The late answer is dropped. The next ask is a day after the first one.
        for _ in 0..<10_000 where !fake.isWaiting {
            updates.checkIfDue(isAllowed: true, now: first.advanced(by: day))
            await Task.yield()
        }
        #expect(fake.calls == 2)
        #expect(updates.newer == nil)
        fake.answer("v0.4.0")
        await settle { updates.newer == "0.4.0" }
    }

    @Test func twoCallsInARowAskOnce() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        updates.checkIfDue(isAllowed: true, now: first)
        updates.checkIfDue(isAllowed: true, now: first)
        updates.checkIfDue(isAllowed: true, now: first.advanced(by: day))
        await settle { fake.isWaiting }
        await Task.yield()
        #expect(fake.calls == 1)
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }
        #expect(fake.calls == 1)
    }

    @Test func aFailureKeepsAnEarlierAnswer() async {
        let fake = Fake()
        let updates = Updates(current: "0.2.0", latest: fake.ask)
        let after = ContinuousClock.now
        let first = after.advanced(by: .seconds(30))
        updates.checkIfDue(isAllowed: true, now: first)
        await settle { fake.isWaiting }
        fake.answer("v0.3.0")
        await settle { updates.newer == "0.3.0" }

        let second = first.advanced(by: day)
        updates.checkIfDue(isAllowed: true, now: second)
        await settle { fake.isWaiting }
        #expect(fake.calls == 2)
        fake.fail()
        await Task.yield()
        #expect(updates.newer == "0.3.0")

        for _ in 0..<10_000 where !fake.isWaiting {
            updates.checkIfDue(isAllowed: true, now: second.advanced(by: hour))
            await Task.yield()
        }
        #expect(fake.calls == 3)
        #expect(updates.newer == "0.3.0")
        fake.answer("v0.4.0")
        await settle { updates.newer == "0.4.0" }
    }
}

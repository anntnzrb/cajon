import Testing

@testable import CajonCore

struct FrameTests {
    private let main = Frame(x: 0, y: 0, width: 1_000, height: 800)
    private let window = Frame(x: 100, y: 50, width: 400, height: 300)

    @Test func parksInTheBottomRightCorner() {
        #expect(window.parked(on: [main]) == Frame(x: 999, y: 799, width: 400, height: 300))
    }

    @Test func parksAwayFromADisplayOnTheRight() {
        let right = Frame(x: 1_000, y: 0, width: 1_000, height: 900)
        let parked = window.parked(on: [main, right])
        // The left corner of the main display touches no other display.
        #expect(parked == Frame(x: -399, y: 799, width: 400, height: 300))
    }

    @Test func parksWithoutASliver() {
        #expect(window.parked(on: [main], sliver: 0).x == 1_000)
    }

    @Test(arguments: [997.0, -397.0]) func coversEveryStripInACorner(x: Double) {
        let wide = Frame(x: x, y: 768, width: 400, height: 300)
        let tall = Frame(x: x + (x > 0 ? 2 : -2), y: 734, width: 400, height: 500)
        #expect(
            Frame.strips(of: [wide, tall], on: [main])
                == [Frame(x: max(x, 0), y: 734, width: 3, height: 66)])
    }

    @Test func findsTheStripsOfEachDisplay() {
        let right = Frame(x: 1_000, y: 0, width: 1_000, height: 900)
        let parked = [
            Frame(x: -399, y: 768, width: 400, height: 300),
            Frame(x: 1_999, y: 868, width: 400, height: 300),
        ]
        #expect(
            Frame.strips(of: parked, on: [main, right]) == [
                Frame(x: 0, y: 768, width: 1, height: 32),
                Frame(x: 1_999, y: 868, width: 1, height: 32),
            ])
    }

    @Test func hasNoStripForAWindowThatStayedOnScreenOrIsGone() {
        let gone = Frame(x: 1_000, y: 800, width: 400, height: 300)
        let wide = Frame(x: 960, y: 790, width: 400, height: 300)
        #expect(Frame.strips(of: [window, gone, wide], on: [main]).isEmpty)
    }

    @Test func keepsAFrameThatIsOnADisplay() {
        #expect(window.reachable(on: [main]) == window)
    }

    @Test func keepsAFrameThatThePersonLeftHalfOffScreen() {
        let half = Frame(x: 900, y: 700, width: 400, height: 300)
        #expect(half.reachable(on: [main]) == half)
    }

    @Test func centersAFrameThatIsOnNoDisplay() {
        let lost = window.parked(on: [main])
        #expect(!lost.isReachable(on: [main]))
        #expect(lost.reachable(on: [main]) == Frame(x: 300, y: 250, width: 400, height: 300))
    }

    @Test func keepsTheTitleBarOfALargeWindowOnScreen() {
        let large = Frame(x: 5_000, y: 5_000, width: 2_000, height: 2_000)
        #expect(large.reachable(on: [main]) == Frame(x: 0, y: 0, width: 2_000, height: 2_000))
    }
}

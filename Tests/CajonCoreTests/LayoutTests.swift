import Testing

@testable import CajonCore

struct LayoutTests {
    private static let laptop = Display(
        id: "laptop", frame: Frame(x: 0, y: 0, width: 1_000, height: 800))
    private static let external = Display(
        id: "external", frame: Frame(x: 1_000, y: 0, width: 2_000, height: 1_200))
    private let alone = Layout([laptop])
    private let both = Layout([laptop, external])

    @Test func aWindowStaysOnItsDisplayWhenAnotherOneBecomesMain() {
        let swapped = Layout([
            Display(id: "external", frame: Frame(x: 0, y: 0, width: 2_000, height: 1_200)),
            Display(id: "laptop", frame: Frame(x: -1_000, y: 0, width: 1_000, height: 800)),
        ])
        let window = Frame(x: 100, y: 50, width: 400, height: 300)
        #expect(
            both.translate(window, to: swapped) == Frame(x: -900, y: 50, width: 400, height: 300))
    }

    @Test func aWindowOfAMissingDisplayGoesToTheMainOneInProportion() {
        // In the middle of the free space of the external display.
        let window = Frame(x: 1_800, y: 450, width: 400, height: 300)
        #expect(both.translate(window, to: alone) == Frame(x: 300, y: 250, width: 400, height: 300))
    }

    @Test func aWindowLargerThanTheDisplayKeepsItsTitleBarOnScreen() {
        let window = Frame(x: 1_100, y: 100, width: 1_800, height: 1_000)
        #expect(both.translate(window, to: alone) == Frame(x: 0, y: 0, width: 1_800, height: 1_000))
    }

    @Test func aWindowStaysOnItsDisplayBetweenTwins() {
        let left = Display(id: "twin", frame: Frame(x: 1_000, y: 0, width: 1_000, height: 800))
        let right = Display(id: "twin", frame: Frame(x: 2_000, y: 0, width: 1_000, height: 800))
        let window = Frame(x: 2_100, y: 50, width: 400, height: 300)
        let twins = Layout([Self.laptop, left, right])
        #expect(twins.translate(window, to: Layout([left, right])) == window)
    }

    @Test func mirroredDisplaysCountOnce() {
        let copy = Display(id: "projector", frame: Self.laptop.frame)
        #expect(Layout([Self.laptop, copy]) == alone)
    }

    @Test func noDisplayLeavesTheFrame() {
        let window = Frame(x: 100, y: 50, width: 400, height: 300)
        #expect(alone.translate(window, to: Layout([])) == window)
    }

    @Test func everyTranslatedFrameIsReachable() {
        let layouts = [
            alone, both, Layout([Self.external]),
            Layout([Display(id: "laptop", frame: Frame(x: 0, y: 0, width: 640, height: 480))]),
        ]
        for from in layouts {
            for to in layouts {
                for x in stride(from: -500.0, through: 3_200, by: 100) {
                    for y in stride(from: 0.0, through: 1_300, by: 100) {
                        for size in [100.0, 700, 2_500] {
                            let frame = Frame(x: x, y: y, width: size, height: size)
                            #expect(from.translate(frame, to: to).isReachable(on: to.frames))
                        }
                    }
                }
            }
        }
    }

    @Test func eachLayoutHasItsOwnFrames() {
        let id = WindowID(rawValue: 1)
        let docked = Frame(x: 1_500, y: 100, width: 400, height: 300)
        let undocked = Frame(x: 10, y: 10, width: 400, height: 300)
        var places = Places()
        places.remember([id: docked], in: both)
        places.remember([id: undocked], in: alone)
        #expect(places.frame(of: id, in: both) == docked)
        #expect(places.frame(of: id, in: alone) == undocked)
        places.forget(id)
        #expect(places.frame(of: id, in: both) == nil)
    }

    @Test func onlyTheMostRecentLayoutsAreKept() {
        let id = WindowID(rawValue: 1)
        let frame = Frame(x: 0, y: 0, width: 100, height: 100)
        let layouts = (0...Places.limit).map { number in
            Layout([Display(id: "\(number)", frame: Self.laptop.frame)])
        }
        var places = Places()
        for layout in layouts { places.remember([id: frame], in: layout) }
        #expect(places.layouts.count == Places.limit)
        #expect(places.frame(of: id, in: layouts[0]) == nil)
    }

    @Test func aWindowKeepsItsOnlyPlaceWhenOldLayoutsAreDropped() {
        let hidden = WindowID(rawValue: 1)
        let shown = WindowID(rawValue: 2)
        let frame = Frame(x: 40, y: 40, width: 400, height: 300)
        let layouts = (0...Places.limit).map { number in
            Layout([Display(id: "\(number)", frame: Self.laptop.frame)])
        }
        var places = Places()
        places.remember([hidden: frame], in: layouts[0])
        for layout in layouts { places.remember([shown: frame], in: layout) }
        #expect(places.destination(of: hidden, in: layouts[Places.limit]) == frame)
    }
}

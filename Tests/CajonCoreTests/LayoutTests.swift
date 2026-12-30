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

    /// Each display has a menu bar, and the laptop also has a Dock.
    private let docked = Layout([
        Display(
            id: "external", frame: Frame(x: 0, y: 0, width: 2_000, height: 1_200),
            usable: Frame(x: 0, y: 30, width: 2_000, height: 1_170)),
        Display(
            id: "laptop", frame: Frame(x: 500, y: 1_200, width: 1_000, height: 800),
            usable: Frame(x: 500, y: 1_235, width: 1_000, height: 700)),
    ])

    @Test func aWindowThatFillsItsDisplayFillsTheOtherOne() {
        let onLaptop = Frame(x: 500, y: 1_237, width: 1_000, height: 698)
        let onExternal = Frame(x: 0, y: 30, width: 2_000, height: 1_170)
        #expect(docked.translate(onLaptop, to: docked, display: 0) == onExternal)
        #expect(
            docked.translate(onExternal, to: docked, display: 1)
                == Frame(x: 500, y: 1_235, width: 1_000, height: 700))
        #expect(!docked.isTooSmall(onExternal, for: onExternal))
        #expect(docked.isTooSmall(Frame(x: 0, y: 30, width: 1_000, height: 698), for: onExternal))
    }

    @Test func aWindowOnTheRightHalfKeepsItsWidthAndFillsTheHeight() {
        let half = Frame(x: 1_000, y: 30, width: 1_000, height: 1_170)
        #expect(
            docked.translate(half, to: docked, display: 1)
                == Frame(x: 500, y: 1_235, width: 1_000, height: 700))
    }

    @Test func aSmallWindowKeepsItsSizeOnAnotherDisplay() {
        let window = Frame(x: 700, y: 1_300, width: 400, height: 300)
        let moved = docked.translate(window, to: docked, display: 0)
        #expect((moved.width, moved.height) == (400, 300))
        #expect(docked.display(under: moved) == 0)
        // The display is gone, so the main one takes it.
        #expect(docked.translate(window, to: alone, display: 1).isReachable(on: alone.frames))
    }

    @Test func aWindowGoesToTheDisplayOfItsWorkspaceAndBack() {
        let id = WindowID(rawValue: 1)
        let window = Frame(x: 700, y: 1_300, width: 400, height: 300)
        var places = Places()
        places.remember([id: window], in: docked)
        #expect(places.destination(of: id, in: docked, display: 1) == window)
        let moved = places.destination(of: id, in: docked, display: 0)
        #expect(moved.flatMap { docked.display(under: $0) } == 0)
    }

    @Test func theDockDoesNotMakeAnotherLayout() {
        let withDock = Display(
            id: "laptop", frame: Self.laptop.frame,
            usable: Frame(x: 0, y: 30, width: 1_000, height: 700))
        #expect(Layout([withDock]) == alone)
    }

    @Test func theOrderOfTheOtherDisplaysIsFixed() {
        let third = Display(id: "third", frame: Frame(x: 3_000, y: 0, width: 800, height: 600))
        #expect(
            Layout([Self.laptop, third, Self.external])
                == Layout([Self.laptop, Self.external, third])
        )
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
        #expect(places.destination(of: hidden, in: layouts[Places.limit], display: 0) == frame)
    }
}

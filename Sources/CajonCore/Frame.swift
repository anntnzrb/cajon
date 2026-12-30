/// A position and size in global screen coordinates, where `y` grows downward.
public struct Frame: Hashable, Sendable {
    /// The left edge.
    public var x: Double
    /// The top edge.
    public var y: Double
    /// The width.
    public var width: Double
    /// The height.
    public var height: Double

    private var maxX: Double { x + width }
    private var maxY: Double { y + height }

    /// Creates a frame from its top left corner and size.
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Whether enough of the frame is on a display to see it and drag it.
    public func isReachable(on displays: [Frame]) -> Bool {
        displays.contains { display in
            let shown = overlap(with: display)
            return shown.width >= 20 && shown.height >= 20
        }
    }

    /// The same frame, or a centered one when no display shows it.
    public func reachable(on displays: [Frame]) -> Frame {
        guard !isReachable(on: displays), let display = displays.first else { return self }
        var frame = self
        // A window larger than the display keeps its title bar on screen.
        frame.x = max(display.x, display.x + (display.width - width) / 2)
        frame.y = max(display.y, display.y + (display.height - height) / 2)
        return frame
    }

    /// Where to park a window: the bottom corner of a display that shows least of it.
    ///
    /// macOS moves a window back when no part of it is on a display, so `sliver` points stay.
    public func parked(on displays: [Frame], sliver: Double = 1) -> Frame {
        let corners = displays.flatMap { display in
            [display.maxX - sliver, display.x + sliver - width].map { x in
                Frame(x: x, y: display.maxY - sliver, width: width, height: height)
            }
        }
        // `min` returns the first of equals, so the choice is stable.
        return corners.min { $0.area(on: displays) < $1.area(on: displays) } ?? self
    }

    /// The thin parts of parked windows that the displays show, one for each corner.
    ///
    /// A window that shows more did not go to its corner, so it has none.
    public static func strips(of parked: [Frame], on displays: [Frame]) -> [Frame] {
        displays.flatMap { display in
            let shown = parked.filter { !$0.isReachable(on: displays) }
                .map { $0.part(on: display) }
                .filter { $0.width > 0 && $0.width <= 4 && $0.height > 0 }
            // The parts in one corner all reach the same edge of the display.
            return Dictionary(grouping: shown) { $0.x == display.x }.values
                .compactMap { parts in
                    parts.dropFirst().reduce(parts.first) { $0?.union($1) }
                }
                .sorted { $0.x < $1.x }
        }
    }

    private func union(_ other: Frame) -> Frame {
        let (left, top) = (min(x, other.x), min(y, other.y))
        return Frame(
            x: left, y: top, width: max(maxX, other.maxX) - left,
            height: max(maxY, other.maxY) - top)
    }

    private func part(on display: Frame) -> Frame {
        let size = overlap(with: display)
        return Frame(
            x: max(x, display.x), y: max(y, display.y), width: size.width, height: size.height)
    }

    func area(on displays: [Frame]) -> Double {
        displays.reduce(0) { total, display in
            let shown = overlap(with: display)
            return total + shown.width * shown.height
        }
    }

    private func overlap(with other: Frame) -> (width: Double, height: Double) {
        (
            max(0, min(maxX, other.maxX) - max(x, other.x)),
            max(0, min(maxY, other.maxY) - max(y, other.y))
        )
    }
}

/// One display of a layout.
public struct Display: Hashable, Sendable {
    /// The same for a display each time it is connected.
    public let id: String
    /// Where the display is.
    public let frame: Frame
    /// The part without the menu bar and the Dock.
    public let usable: Frame
    /// The name that macOS shows.
    public let name: String

    /// Creates a display.
    public init(id: String, frame: Frame, usable: Frame? = nil, name: String = "") {
        self.id = id
        self.frame = frame
        self.usable = usable ?? frame
        self.name = name
    }

    /// The Dock can change its size, and the display is still the same.
    public static func == (one: Display, other: Display) -> Bool {
        one.id == other.id && one.frame == other.frame
    }

    /// Uses the same values as `==`.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(frame)
    }

    /// Whether a frame takes the whole width of the usable part.
    fileprivate func isFilledAcross(by frame: Frame) -> Bool {
        abs(frame.x - usable.x) <= Self.tolerance
            && abs(frame.width - usable.width) <= Self.tolerance
    }

    /// Whether a frame takes the whole height of the usable part.
    fileprivate func isFilledDown(by frame: Frame) -> Bool {
        abs(frame.y - usable.y) <= Self.tolerance
            && abs(frame.height - usable.height) <= Self.tolerance
    }

    /// Enough for the gaps that other programs leave around a window.
    private static let tolerance = 16.0
}

/// The displays in use at one time: which ones, where, and how large.
///
/// The main one is first. The others have a fixed order, so each one keeps its workspace.
public struct Layout: Hashable, Sendable {
    /// The displays, without the copies that mirroring makes.
    public let displays: [Display]

    /// Creates a layout from every display that macOS lists.
    public init(_ displays: [Display]) {
        let distinct: [Display] = displays.reduce(into: []) { kept, display in
            if !kept.contains(where: { $0.frame == display.frame }) { kept.append(display) }
        }
        let others = distinct.dropFirst().sorted {
            ($0.id, $0.frame.x, $0.frame.y) < ($1.id, $1.frame.x, $1.frame.y)
        }
        self.displays = distinct.prefix(1) + others
    }

    /// Where the displays are.
    public var frames: [Frame] { displays.map(\.frame) }

    /// The display that shows most of a frame. `nil` when none shows enough of it.
    public func display(under frame: Frame) -> Int? {
        let most = displays.indices.max {
            frame.area(on: [displays[$0].frame]) < frame.area(on: [displays[$1].frame])
        }
        return most.flatMap { frame.isReachable(on: [displays[$0].frame]) ? $0 : nil }
    }

    /// Whether a window has to become larger to fill its display like `place` does.
    public func isTooSmall(_ frame: Frame, for place: Frame) -> Bool {
        guard let display = display(under: place).map({ displays[$0] }) else { return false }
        return display.isFilledAcross(by: place) && !display.isFilledAcross(by: frame)
            || display.isFilledDown(by: place) && !display.isFilledDown(by: frame)
    }

    /// Where a frame of this layout goes in another one, or on another display.
    ///
    /// Without a display, a window stays on its own, or goes to the main one if its own is gone.
    /// It keeps its distance from the edges, in proportion when the size of the display is
    /// different. A window that filled its display fills the new one.
    public func translate(_ frame: Frame, to other: Layout, display: Int? = nil) -> Frame {
        guard let main = other.displays.first,
            let old = self.display(under: frame).map({ displays[$0] })
        else { return frame.reachable(on: other.frames) }
        // Two monitors of the same model can have the same identity.
        let same = other.displays.filter { $0.id == old.id }
        let own = same.first { $0.frame == old.frame } ?? same.first ?? main
        let new =
            display.map { other.displays.indices.contains($0) ? other.displays[$0] : main }
            ?? own
        var moved = frame
        moved.x = Self.scale(
            frame.x - old.frame.x, from: old.frame.width - frame.width,
            to: new.frame.width - frame.width, isSame: old.frame.width == new.frame.width)
        moved.y = Self.scale(
            frame.y - old.frame.y, from: old.frame.height - frame.height,
            to: new.frame.height - frame.height, isSame: old.frame.height == new.frame.height)
        moved.x += new.frame.x
        moved.y += new.frame.y
        if old.isFilledAcross(by: frame) {
            (moved.x, moved.width) = (new.usable.x, new.usable.width)
        }
        if old.isFilledDown(by: frame) {
            (moved.y, moved.height) = (new.usable.y, new.usable.height)
        }
        return moved.reachable(on: other.frames)
    }

    /// Scales a distance from an edge by the free space beside the window.
    private static func scale(
        _ offset: Double, from oldSpace: Double, to newSpace: Double, isSame: Bool
    ) -> Double {
        if isSame { return offset }
        guard oldSpace > 0, newSpace > 0 else { return 0 }
        return (min(max(offset / oldSpace, 0), 1) * newSpace).rounded()
    }
}

/// Where each window was in each layout, so that it returns there with the same displays.
public struct Places: Equatable, Sendable {
    /// Enough for a desk, an office, a projector, and a few resolutions.
    public static let limit = 8

    /// The most recent layout first.
    public private(set) var layouts: [(layout: Layout, frames: [WindowID: Frame])] = []

    /// Creates an empty memory.
    public init() {}

    /// Compares every layout and frame.
    public static func == (one: Places, other: Places) -> Bool {
        one.layouts.elementsEqual(other.layouts) {
            $0.layout == $1.layout && $0.frames == $1.frames
        }
    }

    /// Where a window was the last time that these displays were in use.
    public func frame(of id: WindowID, in layout: Layout) -> Frame? {
        layouts.first { $0.layout == layout }?.frames[id]
    }

    /// Where a window goes on a display of a layout: its place there, or its last one translated.
    public func destination(of id: WindowID, in layout: Layout, display: Int) -> Frame? {
        if let known = frame(of: id, in: layout) {
            let isThere = layout.display(under: known) ?? display == display
            return isThere
                ? known.reachable(on: layout.frames)
                : layout.translate(known, to: layout, display: display)
        }
        guard let last = layouts.first(where: { $0.frames[id] != nil }), let frame = last.frames[id]
        else { return nil }
        return last.layout.translate(frame, to: layout, display: display)
    }

    /// Stores the frames of some windows. The others keep theirs.
    public mutating func remember(_ frames: [WindowID: Frame], in layout: Layout) {
        let index = layouts.firstIndex { $0.layout == layout }
        let known = index.map { layouts.remove(at: $0).frames } ?? [:]
        layouts.insert((layout, known.merging(frames) { $1 }), at: 0)
        while layouts.count > Self.limit {
            let oldest = layouts.removeLast()
            // A parked window can have its only place there, and without one it cannot return.
            for (id, frame) in oldest.frames
            where !layouts.contains(where: { $0.frames[id] != nil }) {
                layouts[0].frames[id] = oldest.layout.translate(frame, to: layout)
            }
        }
    }

    /// Forgets a closed window.
    public mutating func forget(_ id: WindowID) {
        for index in layouts.indices { layouts[index].frames[id] = nil }
    }
}

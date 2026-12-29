/// One display of a layout.
public struct Display: Hashable, Sendable {
    /// The same for a display each time it is connected.
    public let id: String
    /// Where the display is.
    public let frame: Frame

    /// Creates a display.
    public init(id: String, frame: Frame) {
        self.id = id
        self.frame = frame
    }
}

/// The displays in use at one time: which ones, where, and how large. The main one is first.
public struct Layout: Hashable, Sendable {
    /// The displays, without the copies that mirroring makes.
    public let displays: [Display]

    /// Creates a layout from every display that macOS lists.
    public init(_ displays: [Display]) {
        self.displays = displays.reduce(into: []) { kept, display in
            if !kept.contains(where: { $0.frame == display.frame }) { kept.append(display) }
        }
    }

    /// Where the displays are.
    public var frames: [Frame] { displays.map(\.frame) }

    /// Where a frame of this layout goes in another one.
    ///
    /// A window stays on its display, or goes to the main one if its display is gone. It keeps
    /// its distance from the edges, in proportion when the size of the display is different.
    public func translate(_ frame: Frame, to other: Layout) -> Frame {
        guard let main = other.displays.first,
            let old = displays.max(by: { frame.area(on: [$0.frame]) < frame.area(on: [$1.frame]) }),
            frame.isReachable(on: [old.frame])
        else { return frame.reachable(on: other.frames) }
        // Two monitors of the same model can have the same identity.
        let same = other.displays.filter { $0.id == old.id }
        let new = same.first { $0.frame == old.frame } ?? same.first ?? main
        var moved = frame
        moved.x = Self.scale(
            frame.x - old.frame.x, from: old.frame.width - frame.width,
            to: new.frame.width - frame.width, isSame: old.frame.width == new.frame.width)
        moved.y = Self.scale(
            frame.y - old.frame.y, from: old.frame.height - frame.height,
            to: new.frame.height - frame.height, isSame: old.frame.height == new.frame.height)
        moved.x += new.frame.x
        moved.y += new.frame.y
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

    /// Where a window goes in a layout: its place there, or its last one translated.
    public func destination(of id: WindowID, in layout: Layout) -> Frame? {
        if let known = frame(of: id, in: layout) { return known.reachable(on: layout.frames) }
        guard let last = layouts.first(where: { $0.frames[id] != nil }), let frame = last.frames[id]
        else { return nil }
        return last.layout.translate(frame, to: layout)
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

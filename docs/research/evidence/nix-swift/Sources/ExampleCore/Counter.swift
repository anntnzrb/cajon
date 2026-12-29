/// Counts key presses.
public struct Counter: Equatable, Sendable {
    /// The number of presses.
    public private(set) var presses = 0

    /// Creates a counter at zero.
    public init() {}

    /// Records one press.
    public mutating func record() {
        precondition(presses < 100, "too many presses")
        presses += 1
    }
}

package import CajonCore

/// A frame in a reply or a file.
package struct WindowFrame: Codable, Equatable, Sendable {
    package let x: Double
    package let y: Double
    package let width: Double
    package let height: Double

    package init(_ frame: Frame) {
        (x, y, width, height) = (frame.x, frame.y, frame.width, frame.height)
    }

    package var frame: Frame { Frame(x: x, y: y, width: width, height: height) }
}

package import Foundation

/// One call to macOS.
package struct CallRecord: Codable, Equatable {
    package let call: String
    package let window: UInt32?
    package let pid: Int32
    package let result: String
    package let ms: Double

    package init(call: String, window: UInt32?, pid: Int32, result: String, ms: Double) {
        self.call = call
        self.window = window
        self.pid = pid
        self.result = result
        self.ms = ms
    }
}

/// One thing the manager did, and why. It holds no window titles.
package struct Entry: Codable {
    /// Which workspace a display shows.
    package struct Shown: Codable, Equatable {
        package let id: String
        package let workspace: String

        package init(id: String, workspace: String) {
            self.id = id
            self.workspace = workspace
        }
    }

    package let seq: Int
    package let time: Date
    /// `shortcut`, `client`, `macos`, `menu`, or `manager`.
    package let cause: String
    package let trigger: String
    package let result: String
    package let ms: Double
    package let active: String
    package let previous: String?
    package let focused: UInt32?
    /// The main one first. Missing in the entries of version 0.1.0.
    package let displays: [Shown]?
    package let actions: [String]
    /// Present only for a client that asked for `--debug`, and in the file.
    package var calls: [CallRecord]?

    package init(
        seq: Int, time: Date, cause: String, trigger: String, result: String, ms: Double,
        active: String, previous: String?, focused: UInt32?, displays: [Shown]?,
        actions: [String], calls: [CallRecord]?
    ) {
        self.seq = seq
        self.time = time
        self.cause = cause
        self.trigger = trigger
        self.result = result
        self.ms = ms
        self.active = active
        self.previous = previous
        self.focused = focused
        self.displays = displays
        self.actions = actions
        self.calls = calls
    }
}

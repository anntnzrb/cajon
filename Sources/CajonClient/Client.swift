import CajonProtocol
import Foundation

/// Talks to the running manager.
package enum Client {
    /// Sends one line, prints the reply, and returns the exit status.
    package static func send(_ line: String) -> Int32 {
        let request: Request
        do {
            request = try Request(line)
        } catch {
            write(Refusal(error.rawValue))
            return 2
        }
        do {
            let socket = try LocalSocket.connect(
                to: LocalSocket.path(in: LocalSocket.standardDirectory))
            let handle = FileHandle(fileDescriptor: socket, closeOnDealloc: true)
            try handle.write(contentsOf: Data("\(line)\n".utf8))
            var firstLine = Data()
            var isFirstComplete = false
            while let data = try LocalSocket.receive(from: socket) {
                try FileHandle.standardOutput.write(contentsOf: data)
                guard !isFirstComplete else { continue }
                firstLine += data.prefix { $0 != UInt8(ascii: "\n") }
                isFirstComplete = data.contains(UInt8(ascii: "\n"))
            }
            guard isFirstComplete else {
                write(Refusal("no_reply"))
                return 1
            }
            let outcome = try JSON.decoder.decode(Outcome.self, from: firstLine)
            if let running = outcome.version, running != version {
                Log.error("version \(running) is running, and this is \(version). Restart it.")
            }
            return outcome.ok ? 0 : 1
        } catch is SocketError {
            if request == .doctor {
                write(
                    Diagnosis(
                        ok: false, status: "stopped", problems: [.notRunning], windows: 0,
                        lastCrash: nil))
            } else {
                write(Refusal("not_running"))
            }
            return 1
        } catch {
            Log.error("the request failed: \(error)")
            return 1
        }
    }

    /// The part that every reply has.
    private struct Outcome: Decodable {
        let ok: Bool
        /// Missing in a refusal.
        let version: String?
    }

    private static func write(_ value: some Encodable) {
        guard let data = try? JSON.line(value) else { return }
        FileHandle.standardOutput.write(data)
    }
}

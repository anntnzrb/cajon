package import CajonProtocol
import Foundation

/// Talks to the running manager.
package enum Client {
    /// Runs a command such as `send web`, prints the reply, and returns the exit status.
    package static func send(_ arguments: [String]) -> Int32 {
        let request: Request
        do {
            request = try read(arguments)
        } catch {
            write(Refusal(error.rawValue))
            return 2
        }
        return exchange(request.http) {
            if request == .doctor {
                write(
                    Diagnosis(
                        ok: false, status: "stopped", problems: [.notRunning], windows: 0,
                        lastCrash: nil))
            } else {
                write(Refusal("not_running"))
            }
        }
    }

    /// Reads the arguments of a command. One argument with spaces, such as a quoted variable, must
    /// not become several words. Only the command of `bind` can be one.
    package static func read(_ arguments: [String]) throws(RequestError) -> Request {
        let words = arguments.first == "bind" ? arguments.prefix(2) : arguments[...]
        guard words.allSatisfy({ !$0.isEmpty && !$0.contains(where: \.isWhitespace) }) else {
            throw .badCommand
        }
        return try Request(arguments.joined(separator: " "))
    }

    /// Runs an operation by its name, or by its method and path.
    ///
    /// The manager checks it, so this also works with an operation that this version does not know.
    package static func api(_ arguments: [String]) -> Int32 {
        guard let request = parse(arguments) else {
            write(Refusal("bad_command"))
            return 2
        }
        return exchange(request) { write(Refusal("not_running")) }
    }

    package static func parse(_ arguments: [String]) -> HTTPRequest? {
        var words: [String] = []
        var query: [String: String] = [:]
        var body = Data()
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            switch argument {
            case "--data":
                guard let data = rest.popFirst() else { return nil }
                body = Data(data.utf8)
            case "--param":
                guard let pair = rest.popFirst(), let equals = pair.firstIndex(of: "=") else {
                    return nil
                }
                query[String(pair[..<equals])] = String(pair[pair.index(after: equals)...])
            default: words.append(argument)
            }
        }
        if words.count == 2, words[1].hasPrefix("/") {
            return HTTPRequest(
                method: words[0].uppercased(), path: words[1], query: query, body: body)
        }
        guard words.count == 1, let operation = Operation(rawValue: words[0]) else { return nil }
        return HTTPRequest(
            method: operation.method, path: operation.path, query: query, body: body)
    }

    /// Prints the body as it arrives.
    private static func exchange(_ request: HTTPRequest, notRunning: () -> Void) -> Int32 {
        do {
            let socket = try LocalSocket.connect(
                to: LocalSocket.path(in: LocalSocket.standardDirectory))
            let handle = FileHandle(fileDescriptor: socket, closeOnDealloc: true)
            try handle.write(contentsOf: request.data)
            var received = Data()
            var status: Int?
            var length: Int?
            var printed = 0
            var firstLine = Data()
            var isFirstComplete = false
            while var data = try LocalSocket.receive(from: socket) {
                if status == nil {
                    received += data
                    guard let response = HTTPResponse.split(received) else { continue }
                    (status, length, data) = response
                }
                try FileHandle.standardOutput.write(contentsOf: data)
                printed += data.count
                guard !isFirstComplete else { continue }
                firstLine += data.prefix { $0 != UInt8(ascii: "\n") }
                isFirstComplete = data.contains(UInt8(ascii: "\n"))
            }
            guard let status, printed > 0 || length == 0 else {
                write(Refusal("no_reply"))
                return 1
            }
            guard length ?? printed == printed else {
                Log.error("the reply is not complete, because cajon stopped")
                return 1
            }
            let outcome = try? JSON.decoder.decode(Outcome.self, from: firstLine)
            if let running = outcome?.version, running != version {
                Log.error("version \(running) is running, and this is \(version). Restart it.")
            }
            if status == 400 { return 2 }
            return status == 200 && outcome?.ok != false ? 0 : 1
        } catch is SocketError {
            notRunning()
            return 1
        } catch {
            Log.error("the request failed: \(error)")
            return 1
        }
    }

    /// The part that every reply has, except the description of the operations.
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

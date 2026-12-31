package import CajonProtocol
import Foundation

/// Talks to the running manager.
package enum Client {
    /// Runs a command such as `send web`, prints the reply, and returns the exit status.
    ///
    /// - Parameter report: What the files of the manager say, for `diagnostics` when the connection
    ///   fails for the given reason. The client itself knows only the protocol.
    package static func send(
        _ arguments: [String], report: (_ reason: String) -> String? = { _ in nil }
    ) -> Int32 {
        let isJSON = arguments.contains(jsonOption)
        let request: Request
        do {
            request = try read(arguments)
        } catch {
            let mistake = Mistake(error, in: arguments)
            if isJSON {
                write(Refusal(error.rawValue, message: mistake.line))
            } else {
                Log.error(mistake.text)
            }
            return 2
        }
        var output = Output(request: isJSON ? nil : request)
        return exchange(request.http, &output) { output, error in
            if request == .diagnostics, let error, let text = report(error.description) {
                output.refuse("not_running", message: stopped(error), text: text)
            } else if request == .doctor {
                output.write(
                    Diagnosis(
                        ok: false, status: "stopped",
                        problems: [isBlocked(error) ? .blocked : .notAnswering], windows: 0,
                        displays: 0, lastCrash: nil, settingsFile: nil))
            } else {
                output.refuse("not_running", message: stopped(error))
            }
        }
    }

    /// Prints JSON for programs instead of text for people.
    private static let jsonOption = "--json"

    /// Reads the arguments of a command. One argument with spaces, such as a quoted variable, must
    /// not become several words. Only the command of `bind` can be one.
    package static func read(_ arguments: [String]) throws(RequestError) -> Request {
        // Only a command that has a reply gets past the parser, so it takes the option.
        let arguments = arguments.filter { $0 != jsonOption }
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
            write(
                Refusal(
                    "bad_command", message: Mistake(.badCommand, in: ["api"] + arguments).line))
            return 2
        }
        var output = Output(request: nil)
        return exchange(request, &output) { output, error in
            output.refuse("not_running", message: stopped(error))
        }
    }

    /// Whether macOS refused the connection, for example because of a sandbox. Then a manager can
    /// still run.
    package static func isBlocked(_ error: SocketError?) -> Bool {
        error.map { [EPERM, EACCES].contains($0.code) } ?? false
    }

    /// The message of `not_running`.
    package static func stopped(_ error: SocketError?) -> String {
        isBlocked(error)
            ? "\(Diagnosis.Problem.blocked.message) \(Diagnosis.Problem.blocked.fix)"
            : Refusal.Reason.notRunning.message
    }

    package static func parse(_ arguments: [String]) -> HTTPRequest? {
        var words: [String] = []
        var query: [String: String] = [:]
        var body = Data()
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            switch argument {
            case jsonOption: continue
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
    private static func exchange(
        _ request: HTTPRequest, _ output: inout Output,
        notRunning: (_ output: inout Output, _ error: SocketError?) -> Void
    ) -> Int32 {
        let socket: Int32
        do {
            socket = try LocalSocket.connect(
                to: LocalSocket.path(in: LocalSocket.standardDirectory))
        } catch {
            notRunning(&output, error)
            return 1
        }
        do {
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
                try output.print(data, status: status)
                printed += data.count
                guard !isFirstComplete else { continue }
                firstLine += data.prefix { $0 != UInt8(ascii: "\n") }
                isFirstComplete = data.contains(UInt8(ascii: "\n"))
            }
            guard let status, printed > 0 || length == 0 else {
                output.refuse("no_reply")
                return 1
            }
            guard length ?? printed == printed else {
                Log.error("the reply is not complete, because cajon stopped")
                return 1
            }
            let outcome = try? JSON.decoder.decode(Outcome.self, from: firstLine)
            if let running = outcome?.version, running != version {
                Log.warning("version \(running) is running, and this is \(version). Restart it.")
            }
            if status == 400 { return 2 }
            return status == 200 && outcome?.ok != false ? 0 : 1
        } catch is SocketError {
            // It answered before, so a part of the reply can be printed already.
            notRunning(&output, nil)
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
        /// Only in a refusal.
        let message: String?
    }

    /// Where a reply goes: JSON as it arrives, or text for each complete line.
    private struct Output {
        /// What a person asked. `nil` prints JSON.
        let request: Request?
        private var line = Data()

        init(request: Request?) { self.request = request }

        mutating func print(_ data: Data, status: Int?) throws {
            guard let request else {
                try FileHandle.standardOutput.write(contentsOf: data)
                return
            }
            line += data
            while let end = line.firstIndex(of: UInt8(ascii: "\n")) {
                let reply = Data(line[..<end])
                line = Data(line[line.index(after: end)...])
                if status == 200 {
                    // A manager of another version can answer something that this one cannot read.
                    let text =
                        (try? Text.reply(reply, to: request))
                        ?? String(decoding: reply, as: UTF8.self)
                    if !text.isEmpty {
                        try FileHandle.standardOutput.write(contentsOf: Data((text + "\n").utf8))
                    }
                } else {
                    let outcome = try? JSON.decoder.decode(Outcome.self, from: reply)
                    Log.error(outcome?.message ?? String(decoding: reply, as: UTF8.self))
                }
            }
        }

        mutating func write(_ value: some Encodable) {
            guard let data = try? JSON.line(value) else { return }
            try? print(data, status: 200)
        }

        mutating func refuse(_ error: String, message: String? = nil, text: String? = nil) {
            let refusal = Refusal(error, message: message, text: text)
            guard request != nil else {
                Client.write(refusal)
                return
            }
            Log.error(refusal.message)
            if let text { write(DiagnosticsReport(text: text)) }
        }
    }

    private static func write(_ value: some Encodable) {
        guard let data = try? JSON.line(value) else { return }
        FileHandle.standardOutput.write(data)
    }
}

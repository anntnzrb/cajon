import CajonCore
import Foundation

/// The program: the manager, or a client of the running one.
public enum CommandLineTool {
    private static let usage = """
        Cajón \(version), workspaces for macOS.

        usage: cajon <command>

          run                          manage windows until told to quit
          state                        show the workspaces and windows
          workspace <name>|previous    switch to a workspace
          send <name> [--window <id>]  send a window, or the focused one, to a workspace
          focus <id>                   focus a window
          events [--last <n>] [--debug]
                                       follow the changes, one JSON object per line
          doctor                       say what is wrong and how to fix it

          --help, --version

        Every command except run prints JSON. It exits with 0 when it worked, with 1 when it
        was refused, and with 2 when it was not valid.
        """

    /// Runs one command, and ends the program.
    public static func main(_ arguments: [String]) -> Never {
        switch arguments {
        case ["run"]:
            Runner.shared.run()
        case [] where getppid() == 1:
            // `launchd` is the parent when the app is opened from Finder.
            Runner.shared.run()
        case [], ["--help"]:
            print(usage)
            exit(0)
        case ["--version"]:
            print(version)
            exit(0)
        default:
            exit(send(arguments.joined(separator: " ")))
        }
    }

    private static func send(_ line: String) -> Int32 {
        let request: Request
        do {
            request = try Request(line)
        } catch {
            write(Refusal(error.rawValue))
            return 2
        }
        do {
            let socket = try LocalSocket.connect(to: Storage.standard.socket)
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
            return try JSON.decoder.decode(Outcome.self, from: firstLine).ok ? 0 : 1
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
    }

    private static func write(_ value: some Encodable) {
        guard let data = try? JSON.line(value) else { return }
        FileHandle.standardOutput.write(data)
    }
}

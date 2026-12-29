import CajonClient
import CajonMac
import CajonProtocol
import Foundation

/// The program: the manager, or a client of the running one.
@main
struct Main {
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
          api <operation> [--data <json>] [--param <name>=<value>]
          api <method> <path> [--data <json>] [--param <name>=<value>]
                                       call the HTTP API. `api openapi` describes it

          --help, --version

        Every command except run prints JSON. It exits with 0 when it worked, with 1 when it
        was refused, and with 2 when it was not valid.
        """

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments {
        case ["run"]:
            Runner.shared.run()
        case [] where getppid() == 1:
            // `launchd` is the parent when the app is opened from Finder.
            Runner.shared.run()
        case [], ["--help"]:
            print(usage)
        case ["--version"]:
            print(version)
        default:
            if arguments.first == "api" { exit(Client.api(Array(arguments.dropFirst()))) }
            exit(Client.send(arguments.joined(separator: " ")))
        }
    }
}

import CajonClient
import CajonMac
import CajonProtocol
import Foundation

/// The program: the manager, or a client of the running one.
@main
struct Main {
    private static let usage = """
        cajon \(version), workspaces for macOS.

        usage: cajon <command>

          guide                        explain how to use it, with examples
          run                          manage windows until told to quit
          state                        show the workspaces and windows
          workspace <name>|previous    switch to a workspace
          send <name> [--window <id>]  send a window, or the focused one, to a workspace
          focus <id>                   focus a window
          events [--debug]             follow the changes until stopped, one JSON object per line
          events --last <n> [--debug]  print only the last changes
          doctor                       say what is wrong and how to fix it
          settings                     show the rules and the shortcuts
          rule <app-id> <workspace>|--remove
                                       choose the workspace for new windows of an app
          bind <shortcut> <command>|--remove
                                       choose what a shortcut does, such as option+b
          api <operation> [--data <json>] [--param <name>=<value>]
          api <method> <path> [--data <json>] [--param <name>=<value>]
                                       call the HTTP API. `api openapi` describes it
          unregister                   remove the login item and the permission, before you delete
                                       the app

          --help, --version

        Every command except run, guide, and unregister prints JSON. It exits with 0 when it worked,
        with 1 when it was refused, and with 2 when it was not valid.
        """

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments {
        case ["run"]:
            if getppid() == 1 {
                LoginItem.keepLog()
                LoginItem.leaveToModule()
            }
            Runner.shared.run()
        case [] where getppid() == 1:
            // `launchd` is the parent when the app is opened from Finder.
            LoginItem.keepLog()
            // A second copy has nothing to do, for example when the app is opened twice.
            if Runner.isRunning || LoginItem.start() { exit(0) }
            Runner.shared.run()
        case [], ["--help"], ["-h"], ["help"]:
            print(usage)
        case ["unregister"]:
            exit(LoginItem.unregister() ? 0 : 1)
        case ["guide"]:
            print(Guide.text)
        case ["--version"]:
            print(version)
        default:
            if arguments.first == "api" { exit(Client.api(Array(arguments.dropFirst()))) }
            exit(Client.send(arguments))
        }
    }
}

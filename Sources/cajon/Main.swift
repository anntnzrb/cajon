import CajonClient
import CajonCore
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
          run [--settings <file>]      manage windows until told to quit
          check-settings <file>        check a file for run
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

        Every command except run, check-settings, guide, and unregister prints JSON. It exits with 0
        when it worked, with 1 when it was refused, and with 2 when it was not valid.

        The manual: https://github.com/anntnzrb/cajon/blob/main/docs/manual.md
        """

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments {
        case ["run"]:
            prepareForLaunchd()
            Runner.shared.run()
        case _ where arguments.count == 3 && arguments.starts(with: ["run", "--settings"]):
            prepareForLaunchd()
            Runner.shared.run(declared: settings(in: arguments[2]))
        case _ where arguments.count == 2 && arguments[0] == "check-settings":
            _ = settings(in: arguments[1])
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

    private static func prepareForLaunchd() {
        guard getppid() == 1 else { return }
        LoginItem.keepLog()
        LoginItem.leaveToModule()
    }

    private static func settings(in path: String) -> Settings {
        do {
            return try DeclaredSettings.read(URL(filePath: path))
        } catch {
            Log.error("cannot use \(path): \(error)")
            exit(2)
        }
    }
}

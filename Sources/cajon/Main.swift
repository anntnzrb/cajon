import CajonClient
import CajonCore
import CajonMac
import CajonProtocol
import Foundation

/// The program: the manager, or a client of the running one.
@main
struct Main {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch (arguments.first.flatMap(CommandName.init), arguments.dropFirst()) {
        case (let command?, let options) where options.contains("--help") || options.contains("-h"):
            print(command.help)
        case (.run, []):
            prepareForLaunchd()
            Runner.shared.run()
        case (.run, let options) where options.count == 2 && options.first == "--settings":
            prepareForLaunchd()
            check(arguments[2]) { try Runner.shared.declare($0) }
            Runner.shared.run()
        case (.checkSettings, let files) where files.count == 1:
            check(arguments[1]) { _ = try DeclaredSettings.read($0) }
        case (nil, _) where arguments.isEmpty && getppid() == 1:
            // `launchd` is the parent when the app is opened from Finder.
            LoginItem.keepLog()
            // A second copy has nothing to do, for example when the app is opened twice.
            if Runner.isRunning || LoginItem.start() { exit(0) }
            Runner.shared.run()
        case (nil, _) where [[], ["--help"], ["-h"], ["help"]].contains(arguments):
            print(CommandName.help)
        case (nil, let options) where arguments.first == "help" && options.count == 1:
            guard let command = CommandName(rawValue: arguments[1]) else {
                exit(Client.send([arguments[1]]))
            }
            print(command.help)
        case (.unregister, []):
            exit(LoginItem.unregister() ? 0 : 1)
        case (.guide, []):
            print(Guide.text)
        case (nil, _) where arguments == ["--version"]:
            print(version)
        case (.api, let rest):
            exit(Client.api(Array(rest)))
        default:
            exit(Client.send(arguments))
        }
    }

    private static func prepareForLaunchd() {
        guard getppid() == 1 else { return }
        LoginItem.keepLog()
        LoginItem.leaveToModule()
    }

    /// Reads a settings file, or ends the program with an explanation.
    private static func check(_ path: String, _ read: (URL) throws -> Void) {
        do {
            try read(URL(filePath: path))
        } catch {
            Log.error("cannot use \(path). \(DeclaredSettings.explanation(of: error))")
            exit(2)
        }
    }
}

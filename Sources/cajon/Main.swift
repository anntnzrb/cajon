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
        case (.run, let options):
            guard let files = files(options) else { exit(Client.send(arguments)) }
            prepareForLaunchd()
            if let file = files["--settings"] {
                check(file) { try Runner.shared.declare($0) }
            }
            if let file = files["--init"] { Runner.shared.declareInit(URL(filePath: file)) }
            Runner.shared.run()
        case (.checkSettings, let files) where files.count == 1:
            check(arguments[1]) { _ = try SettingsFile.read(Data(contentsOf: $0)) }
        case (nil, _) where arguments.isEmpty && getppid() == 1:
            // `launchd` is the parent when the app is opened from Finder.
            LoginItem.keepLog()
            if let app = Installation.app, Installation.isTemporary(app) {
                TemporaryCopy.explain()
                exit(0)
            }
            // A second copy has nothing to do, for example when the app is opened twice.
            if Runner.isRunning || LoginItem.start() { exit(0) }
            Runner.shared.run()
        case (nil, let options)
        where options.isEmpty && (arguments.first.map(CommandName.helpWords.contains) ?? true):
            print(CommandName.help)
        case (nil, let options) where arguments.first == "help" && options.count == 1:
            guard let command = CommandName(rawValue: arguments[1]) else {
                if (CommandName.helpWords + CommandName.versionWords).contains(arguments[1]) {
                    print(CommandName.help)
                    return
                }
                exit(Client.send([arguments[1]]))
            }
            print(command.help)
        case (.unregister, []):
            exit(LoginItem.unregister() ? 0 : 1)
        case (.guide, []):
            print(Guide.text(documents: Installation.documents))
        case (nil, let options)
        where options.isEmpty && arguments.first.map(CommandName.versionWords.contains) == true:
            print(Installation.version)
        case (.api, let rest):
            exit(Client.api(Array(rest)))
        default:
            exit(
                Client.send(arguments) { reason in
                    MainActor.assumeIsolated { StoppedManager.report(reason) }
                })
        }
    }

    /// The file of each option of `run`. `nil` when one is unknown, repeated, or without a file.
    private static func files(_ options: ArraySlice<String>) -> [String: String]? {
        var files: [String: String] = [:]
        var rest = options
        while let option = rest.popFirst() {
            guard ["--settings", "--init"].contains(option), files[option] == nil,
                let file = rest.popFirst()
            else { return nil }
            files[option] = file
        }
        return files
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
            Log.error("cannot use \(path). \(SettingsFile.explanation(of: error))")
            exit(2)
        }
    }
}

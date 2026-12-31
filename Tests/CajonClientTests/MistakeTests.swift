import CajonClient
import CajonProtocol
import Darwin
import Testing

struct MistakeTests {
    /// The message of a command that the parser refuses.
    private func mistake(_ line: String) throws -> Mistake {
        let arguments = line.split(separator: " ").map(String.init)
        let error = try #require(throws: RequestError.self) { try Client.read(arguments) }
        return Mistake(error, in: arguments)
    }

    @Test(arguments: [
        ("dcotor", "There is no command 'dcotor'. Did you mean 'doctor'?"),
        ("Workspace web", "There is no command 'Workspace'. Did you mean 'workspace'?"),
        ("dance", "There is no command 'dance'. Run `cajon --help`."),
        ("--verison", "There is no option '--verison'. Did you mean '--version'?"),
        ("--json", "A command is missing."),
        ("--version --json", "'--version' does not take '--json'."),
        ("help bind rule", "'help' does not take 'rule'."),
        ("-v", "There is no option '-v'. Run `cajon --help`."),
        ("workspace", "'workspace' needs <name>."),
        ("rule a.b", "'rule' needs <app-id> and <workspace>."),
        ("bind option+b", "'bind' needs <shortcut> and <command>."),
        ("state now", "'state' does not take 'now'."),
        ("focus Safari", "'Safari' is not the number of a window. `cajon state` shows them."),
        ("send web --window x", "'x' is not the number of a window. `cajon state` shows them."),
        ("send web --window", "'--window' needs <id>."),
        ("send web --windw 1", "'send' has no option '--windw'. Did you mean '--window'?"),
        ("state --jsn", "'state' has no option '--jsn'. Did you mean '--json'?"),
        ("events --last x", "'x' is not a number."),
        ("guide --json", "'guide' does not take '--json'."),
        (
            "bind option+b state",
            "'state' is not valid. A shortcut runs `workspace`, `send`, or `focus`."
        ),
        (
            "bind option+return run ~/bin/my-script",
            "Only the settings file can make a shortcut start a program. `cajon settings` shows "
                + "where it is."
        ),
        (
            "bind option+return run",
            "Only the settings file can make a shortcut start a program. `cajon settings` shows "
                + "where it is."
        ),
        ("bind option+b workspace", "'workspace' needs <name>."),
    ])
    func namesTheWrongWord(_ line: String, _ message: String) throws {
        #expect(try mistake(line).message == message)
    }

    /// The rule is known, so the usage would not help.
    @Test(arguments: [
        ("workspace Web!", "'Web!' is not valid. A workspace name"),
        ("rule a.b Web", "'Web' is not valid. A workspace name"),
        ("bind option+b send Web", "'Web' is not valid. A workspace name"),
        ("bind b send web", "'b' is not valid. A shortcut"),
    ])
    func explainsAValue(_ line: String, _ message: String) throws {
        let mistake = try mistake(line)
        #expect(mistake.message.hasPrefix(message))
        #expect(mistake.usage.isEmpty)
    }

    @Test func aProgramNeedsTheSettingsFile() throws {
        let mistake = try mistake("bind option+return run x")
        #expect(!mistake.message.contains("option+return"))
        #expect(mistake.usage.isEmpty)
    }

    @Test func showsTheUsage() throws {
        let mistake = try mistake("workspace")
        #expect(
            mistake.text == """
                'workspace' needs <name>.

                usage:
                  cajon workspace <name>
                  cajon workspace previous
                """)
        #expect(
            mistake.line
                == "'workspace' needs <name>. Usage: `cajon workspace <name>` or "
                + "`cajon workspace previous`.")
    }

    @Test func namesAnUnknownOperation() {
        #expect(
            Mistake(.badCommand, in: ["api", "stat"]).message
                == "There is no operation 'stat'. Did you mean 'state'?")
    }

    @Test func aQuotedArgumentIsNotSeveralWords() {
        #expect(
            Mistake(.badCommand, in: ["send", "web --window 1"]).message
                == "'web --window 1' is not one word.")
    }

    @Test func jsonDoesNotChangeTheRequest() throws {
        #expect(try Client.read(["state", "--json"]) == .state)
        #expect(try Client.read(["--json", "send", "web"]) == Client.read(["send", "web"]))
    }

    /// A manager can run then, so this must not say that none does.
    @Test func aBlockedConnectionIsNotCalledStopped() {
        for code in [EPERM, EACCES] {
            let error = SocketError("connect", code: code)
            #expect(Client.isBlocked(error))
            #expect(!Client.stopped(error).contains("not running"))
        }
        let refused = SocketError("connect", code: ECONNREFUSED)
        #expect(!Client.isBlocked(refused))
        #expect(Client.stopped(refused) == Refusal("not_running").message)
    }
}

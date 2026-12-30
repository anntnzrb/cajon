import CajonClient
import CajonCore
import CajonProtocol
import Testing

struct GuideTests {
    /// The commands in the code blocks of the guide.
    private static let commands = Guide.text.split(separator: "```bash\n").dropFirst()
        .flatMap {
            $0.prefix(upTo: $0.firstRange(of: "```")?.lowerBound ?? $0.endIndex)
                .split(separator: "\n")
        }
        .map(String.init)

    @Test func showsCommands() {
        #expect(Self.commands.count > 10)
    }

    @Test(arguments: commands)
    func everyCommandIsValid(_ command: String) throws {
        let words = command.split(separator: " ", maxSplits: 2).map(String.init)
        #expect(words.first == "cajon")
        guard words[1] == "api" else {
            _ = try Client.read(command.split(separator: " ").dropFirst().map(String.init))
            return
        }
        // The only quotes are around the JSON.
        let parts = words[2].split(separator: "'").map(String.init)
        let arguments = parts[0].split(separator: " ").map(String.init) + parts.dropFirst()
        _ = try Request(try #require(Client.parse(arguments)))
    }

    /// An agent reads the replies, so it asks for JSON.
    @Test(arguments: commands)
    func everyReplyIsJSON(_ command: String) throws {
        let words = command.split(separator: " ")
        let name = try #require(CommandName(rawValue: String(words[1])))
        #expect(words.contains("--json") == name.takesJSON)
    }

    @Test func namesEveryKey() {
        for key in Shortcut.keys where key.count > 1 && !key.hasPrefix("f") {
            #expect(Guide.text.contains("`\(key)`"), "\(key)")
        }
    }

    @Test func addsTheDocumentsWhenTheAppHasThem() {
        #expect(Guide.text(documents: nil) == Guide.text)
        let folder = "/Applications/cajon.app/Contents/Resources/docs"
        let guide = Guide.text(documents: folder)
        #expect(guide.hasPrefix(Guide.text))
        #expect(guide.contains(folder))
        #expect(guide.contains("\n\n## Read more\n"))
        for name in ["manual.md", "configuration.md", "cli.md"] {
            #expect(guide.contains(name), "\(name)")
        }
        #expect(guide.contains(Installation.page("Sources")))
    }

    @Test func oneArgumentDoesNotBecomeSeveralWords() throws {
        #expect(throws: RequestError.badCommand) { try Client.read(["send", "web --window 6011"]) }
        #expect(throws: RequestError.badCommand) { try Client.read(["rule", "a.b --remove", ""]) }
        #expect(
            try Client.read(["bind", "option+b", "workspace web"])
                == Client.read(["bind", "option+b", "workspace", "web"]))
    }
}

import CajonClient
import CajonCore
import CajonProtocol
import Foundation
import Testing

/// Keeps the examples for people valid.
struct DocumentationTests {
    private static let pages = ["cli.md", "configuration.md", "install.md", "manual.md"]

    @Test(arguments: pages)
    func everyCommandIsValid(_ page: String) throws {
        let commands = try Self.blocks("bash", in: page).flatMap(Self.commands)
        #expect(!commands.isEmpty)
        for command in commands {
            #expect(throws: Never.self, "\(command)") { try Self.check(command) }
        }
    }

    @Test func everySettingsFileIsValid() throws {
        let files = try Self.settingsFiles()
        #expect(files.count > 3)
        for file in files {
            #expect(throws: Never.self, "\(file)") { try DeclaredSettings.read(Data(file.utf8)) }
        }
    }

    @Test func theStandardSettingsAreComplete() throws {
        let file = try #require(try Self.settingsFiles().first)
        let text = try JSON.decoder.decode(SettingsText.self, from: Data(file.utf8))
        #expect(text == SettingsText(.standard))
    }

    @Test func configurationNamesEveryKey() throws {
        let page = try Self.text("configuration.md")
        for key in Shortcut.keys where key.count > 1 && !key.hasPrefix("f") {
            #expect(page.contains("`\(key)`"), "\(key)")
        }
    }

    private static func settingsFiles() throws -> [String] {
        try blocks("json", in: "configuration.md")
    }

    private static func text(_ page: String) throws -> String {
        let root = URL(filePath: #filePath).appending(path: "../../..").standardized
        return try String(contentsOf: root.appending(path: "docs/\(page)"), encoding: .utf8)
    }

    /// The code blocks of one language, also when they are part of a list.
    private static func blocks(_ language: String, in page: String) throws -> [String] {
        try text(page).split(separator: "```\(language)\n").dropFirst().map {
            String($0.prefix(upTo: $0.firstRange(of: "```")?.lowerBound ?? $0.endIndex))
        }
    }

    /// The arguments of each `cajon` in a block, also inside a pipe or a substitution.
    private static func commands(in block: String) -> [[String]] {
        var commands: [[String]] = []
        var words: [String] = []
        var word = ""
        var quote: Character?
        func endWord() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        func endCommand() {
            endWord()
            if words.first == "cajon" { commands.append(Array(words.dropFirst())) }
            words = []
        }
        for line in block.split(separator: "\n") {
            for character in line {
                if let open = quote {
                    if character == open { quote = nil } else { word.append(character) }
                } else if character == "#", word.isEmpty {
                    break
                } else if "'\"".contains(character) {
                    quote = character
                } else if "|&;()<>".contains(character) {
                    endCommand()
                } else if character == " " {
                    endWord()
                } else {
                    word.append(character)
                }
            }
            if quote == nil { endCommand() }
        }
        return commands
    }

    private static func check(_ arguments: [String]) throws {
        switch arguments.first {
        case "guide", "--help", "--version", "run", "unregister", "check-settings":
            return
        case "api":
            _ = try Request(try #require(Client.parse(Array(arguments.dropFirst()))))
        default:
            // A loop in the shell gives the number.
            _ = try Client.read(arguments.map { $0 == "$id" ? "1" : $0 })
        }
    }
}

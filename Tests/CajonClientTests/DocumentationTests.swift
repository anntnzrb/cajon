import CajonClient
import CajonCore
import CajonProtocol
import Foundation
import Testing

/// Keeps the documents for people equal to the program.
///
/// The parts between `<!-- generated: name -->` and `<!-- end -->` come from the code. To write them
/// again, run the tests with `UPDATE_DOCS=1`.
struct DocumentationTests {
    private static let pages = [
        "README.md", "docs/cli.md", "docs/configuration.md", "docs/install.md", "docs/manual.md",
    ]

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
            #expect(throws: Never.self, "\(file)") { try SettingsFile.read(Data(file.utf8)) }
        }
    }

    @Test(arguments: ["docs/cli.md", "docs/configuration.md"])
    func generatedPartsAreCurrent(_ page: String) throws {
        let old = try Self.text(page)
        let new = try Self.generated(old)
        if ProcessInfo.processInfo.environment["UPDATE_DOCS"] != nil {
            try new.write(to: Self.file(page), atomically: true, encoding: .utf8)
        } else {
            #expect(
                old == new,
                "Run `UPDATE_DOCS=1 swift test --disable-xctest --filter DocumentationTests`")
        }
    }

    /// Every command has its own section, with its forms.
    @Test func everyCommandIsDescribed() throws {
        let page = try Self.text("docs/cli.md")
        let described = page.split(separator: "\n").filter { $0.hasPrefix("### cajon ") }
        #expect(
            described.map(String.init) == CommandName.allCases.map { "### cajon \($0.rawValue)" })
        for command in CommandName.allCases {
            #expect(page.contains("<!-- generated: cajon \(command.rawValue) -->"), "\(command)")
        }
    }

    /// A pipe reads JSON, because the text for people can change.
    @Test(arguments: pages)
    func aPipeReadsJSON(_ page: String) throws {
        for block in try Self.blocks("bash", in: page) {
            for line in block.split(separator: "\n") where line.contains("jq") {
                let hasJSON = line.contains(/cajon [a-z]+[^|]* --json[^|]* \|/)
                #expect(hasJSON, "\(line)")
            }
        }
    }

    /// The manual teaches what people use, and the guide what agents use.
    @Test func everyCommandIsTaught() throws {
        let manual = try Self.text("docs/manual.md") + Self.text("docs/configuration.md")
        for command in CommandName.allCases {
            let words = "cajon \(command.rawValue)"
            if ![.guide, .api, .unregister].contains(command) {
                #expect(manual.contains(words), "The manual lacks \(words)")
            }
            if ![.guide, .run, .checkSettings, .unregister].contains(command) {
                #expect(Guide.text.contains(words), "The guide lacks \(words)")
            }
        }
    }

    @Test(arguments: CommandName.allCases.flatMap(\.forms).map(\.usage))
    func everyFormIsValid(_ usage: String) throws {
        let values = [
            "<name>=<value>": "last=1", "<name>": "web", "<id>": "1", "<n>": "1",
            "<app-id>": "a.b", "<workspace>": "web", "<shortcut>": "option+b",
            "<command>": "workspace web", "<operation>": "state", "<method>": "GET",
            "<path>": "/state", "<file>": "file", "<json>": "{}",
        ]
        let full = usage.filter { !"[]".contains($0) }
        let short = usage.replacing(/\ \[.*\]/, with: "")
        for form in [full, short] {
            // The longest first, because one is part of another.
            let text = values.sorted { $0.key.count > $1.key.count }
                .reduce(form) { $0.replacing($1.key, with: $1.value) }
            #expect(!text.contains("<"), "\(text)")
            let arguments = text.split(separator: " ").map(String.init)
            if arguments.first == "api" {
                #expect(Client.parse(Array(arguments.dropFirst())) != nil)
            } else {
                try Self.check(arguments)
            }
        }
    }

    @Test func everyOperationIsDescribed() throws {
        let page = try Self.text("docs/cli.md")
        for operation in Operation.allCases {
            let row = "| `\(operation.rawValue)` | `\(operation.method) \(operation.path)` |"
            #expect(page.contains(row), "\(row)")
        }
    }

    /// Another test compares the schemas with the replies.
    @Test func everyFieldOfAReplyIsDescribed() throws {
        let document = try JSONSerialization.jsonObject(with: Data(OpenAPI.document.utf8))
        let components = try #require((document as? [String: Any])?["components"] as? [String: Any])
        let known = Self.fields(of: components)
        let page = try Self.text("docs/cli.md")
        let examples = try Self.blocks("json", in: "docs/cli.md")
        for name in known {
            #expect(page.contains("`\(name)`") || page.contains("\"\(name)\":"), "\(name)")
        }
        for example in examples {
            // The keys of these two are names that a person chose.
            let text = example.replacing(/"(rules|shortcuts)": \{[^}]*\}/, with: "\"rules\": 0")
            for match in text.matches(of: /"([a-z_]+)":/) {
                #expect(known.contains(String(match.1)), "\(match.1) is not in a reply")
            }
        }
    }

    @Test func everyRefusalHasItsReason() {
        let errors =
            RequestError.allCases.map(\.rawValue) + CommandError.allCases.map(\.rawValue)
        for error in errors { #expect(Refusal.Reason(rawValue: error) != nil, "\(error)") }
    }

    @Test func configurationNamesEveryKey() throws {
        let page = try Self.text("docs/configuration.md")
        for key in Shortcut.keys where key.count > 1 && !key.hasPrefix("f") {
            #expect(page.contains("`\(key)`"), "\(key)")
        }
    }

    /// An agent looks here for the call that a new macOS broke.
    @Test func everyCallToMacOSIsListed() throws {
        let page = try Self.text("docs/macos-updates.md")
        let calls =
            /\b(?:_?(?:AX|CG|TIS)[A-Z][A-Za-z]+|proc_[a-z]+|responsibility_\w+|IsSecure\w+|RegisterEventHotKey|InstallEventHandler)(?=\()/
        let names = /"((?:AX|CGS|kCGS|NSScreen|com\.apple\.Win)\w+)"/
        // These only make a value, and the option is a part of the call that is listed.
        let values: Set = ["CGPoint", "CGRect", "CGSize", "AXTrustedCheckOptionPrompt"]
        var found: Set<String> = []
        for folder in ["Sources/CajonMac", "Sources/MacPrivate"] {
            for file in try FileManager.default.subpathsOfDirectory(
                atPath: Self.file(folder).path)
            where file.hasSuffix(".swift") || file.hasSuffix(".c") {
                let code = try Self.text("\(folder)/\(file)")
                found.formUnion(code.matches(of: calls).map { String($0.output) })
                found.formUnion(code.matches(of: names).map { String($0.1) })
            }
        }
        #expect(found.count > 20)
        for name in found.subtracting(values).sorted() {
            #expect(page.contains("`\(name)`"), "docs/macos-updates.md lacks \(name)")
        }
    }

    /// The other way around, for the tests that the page names.
    @Test func everyNamedWindowTestExists() throws {
        let tests = try Self.text("Tests/WindowTests/WindowTests.swift")
        let row = /Tests?: ((?:`\w+`(?:, )?)+)/
        let named = try Self.text("docs/macos-updates.md").matches(of: row)
        #expect(!named.isEmpty)
        for name in named.flatMap({ $0.1.matches(of: /\w+/) }) {
            #expect(tests.contains("func \(name.output)("), "\(name.output)")
        }
    }

    private static func settingsFiles() throws -> [String] {
        try blocks("json", in: "docs/configuration.md")
    }

    /// The page with its generated parts written again.
    private static func generated(_ page: String) throws -> String {
        let part = /<!-- generated: ([^>]*) -->\n(?:.*?\n)??<!-- end -->/.dotMatchesNewlines()
        return try page.replacing(part) { match in
            "<!-- generated: \(match.1) -->\n\n\(try content(String(match.1)))\n\n<!-- end -->"
        }
    }

    private static func content(_ name: String) throws -> String {
        switch name {
        case "commands":
            return table(
                ["Command", "Effect"],
                CommandName.allCases.flatMap { command in
                    command.forms.map { form in
                        [
                            "[`cajon \(form.usage)`](#cajon-\(command.rawValue))",
                            form.summary.prefix(1).uppercased() + form.summary.dropFirst(),
                        ]
                    }
                })
        case "problems":
            return table(
                ["`code`", "Meaning"],
                Diagnosis.Problem.Code.allCases.map { ["`\($0.rawValue)`", $0.meaning] })
        case "refusals":
            return table(
                ["`error`", "`message`", "HTTP status"],
                Refusal.Reason.allCases.map {
                    ["`\($0.rawValue)`", $0.message, $0.status.map { String($0) } ?? "None"]
                })
        case "standard settings":
            let empty = Settings(initialWorkspace: .first, rules: [:], shortcuts: [:])
            return "```json\n\(SettingsFile.text(.standard, over: empty))```"
        default:
            let command = try #require(
                CommandName.allCases.first { "cajon \($0.rawValue)" == name }, "\(name)")
            let forms = command.forms.map { "cajon \($0.usage)" }
            return "```text\n\(forms.joined(separator: "\n"))\n```"
        }
    }

    private static func table(_ head: [String], _ rows: [[String]]) -> String {
        ([head, head.map { _ in "---" }] + rows)
            .map { "| \($0.joined(separator: " | ")) |" }.joined(separator: "\n")
    }

    /// The names of the properties, at any depth.
    private static func fields(of schema: Any) -> Set<String> {
        if let list = schema as? [Any] {
            return list.reduce(into: []) { $0.formUnion(fields(of: $1)) }
        }
        guard let object = schema as? [String: Any] else { return [] }
        let own = (object["properties"] as? [String: Any]).map { Set($0.keys) } ?? []
        return object.values.reduce(into: own) { $0.formUnion(fields(of: $1)) }
    }

    private static func file(_ page: String) -> URL {
        URL(filePath: #filePath).appending(path: "../../..").standardized.appending(path: page)
    }

    private static func text(_ page: String) throws -> String {
        try String(contentsOf: file(page), encoding: .utf8)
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
        if arguments.last == "--help", let name = arguments.first {
            #expect(arguments.count == 1 || CommandName(rawValue: name) != nil)
            return
        }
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

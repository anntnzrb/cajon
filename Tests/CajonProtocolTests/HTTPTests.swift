@testable import CajonCore
@testable import CajonProtocol
import Foundation
import Testing

struct HTTPTests {
    private static let web = Workspace(known: "web")
    private static let window = WindowID(rawValue: 6011)
    private static let app = AppID(known: "org.mozilla.firefox")
    private static let shortcut = Shortcut(modifiers: [.option, .shift], key: "b")

    @Test(arguments: [
        Request.state, .doctor, .diagnostics, .openapi, .events(last: nil, debug: false),
        .events(last: 0, debug: false),
        .events(last: 20, debug: true), .command(.previous), .command(.workspace(web)),
        .command(.send(web, nil)), .command(.send(web, window)), .command(.focus(window)),
        .settings, .reload, .change(.rule(app, web)), .change(.rule(app, nil)),
        .change(.shortcut(shortcut, .send(web, nil))), .change(.shortcut(shortcut, nil)),
    ])
    func survivesTheTrip(_ request: Request) throws {
        let http = try #require(try HTTPRequest.read(request.http.data))
        #expect(http == request.http)
        #expect(try Request(http) == request)
        if request != .openapi { #expect(try Request(request.line) == request) }
    }

    @Test func waitsUntilTheWholeRequestHasArrived() throws {
        let data = Request.command(.send(Self.web, Self.window)).http.data
        for count in 0..<data.count {
            #expect(try HTTPRequest.read(data.prefix(count)) == nil)
        }
    }

    @Test(arguments: [
        ("POST", "/workspace", "", RequestError.badRequest),
        ("POST", "/workspace", "{}", .badRequest),
        ("POST", "/workspace", #"{"workspace":"Web"}"#, .invalidWorkspace),
        ("POST", "/workspace", #"{"workspace":4}"#, .badRequest),
        ("POST", "/send", #"{"workspace":"web","windw":6011}"#, .badRequest),
        ("POST", "/send", #"{"workspace":"web","window":"6011"}"#, .badRequest),
        ("POST", "/focus", #"{"window":-1}"#, .badRequest),
        ("POST", "/rule", #"{"app_id":"a b","workspace":"web"}"#, .invalidApp),
        ("POST", "/rule", #"{"workspace":"web"}"#, .badRequest),
        ("POST", "/bind", #"{"shortcut":"b","command":"workspace web"}"#, .invalidShortcut),
        ("POST", "/bind", #"{"shortcut":"option+b","command":"state"}"#, .badCommand),
        ("POST", "/bind", #"{"shortcut":"option+return","command":"run x"}"#, .programNotAllowed),
        ("POST", "/bind", #"{"shortcut":"option+return","command":"run"}"#, .programNotAllowed),
        ("GET", "/workspace", "", .unknownOperation),
        ("GET", "/dance", "", .unknownOperation),
    ])
    func refuses(_ method: String, _ path: String, _ body: String, _ error: RequestError) {
        let http = HTTPRequest(method: method, path: path, body: Data(body.utf8))
        #expect(throws: error) { try Request(http) }
    }

    @Test(arguments: [["last": "-1"], ["last": "x"], ["debug": "yes"], ["lats": "1"]])
    func refusesEvents(_ query: [String: String]) {
        let http = HTTPRequest(method: "GET", path: "/events", query: query)
        #expect(throws: RequestError.badRequest) { try Request(http) }
    }

    @Test(arguments: [
        "workspace 4\n", "GET /state HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n",
        "POST /focus HTTP/1.1\r\nContent-Length: -5\r\n\r\n",
    ])
    func refusesBytes(_ text: String) {
        #expect(throws: RequestError.badRequest) { try HTTPRequest.read(Data(text.utf8)) }
    }
}

struct SettingsFileTests {
    private static let web = Workspace(known: "web")
    private static let empty = Settings(initialWorkspace: .first, rules: [:], shortcuts: [:])

    private func read(_ text: String, over base: Settings = .standard) throws -> Settings {
        try SettingsFile.read(Data(text.utf8), over: base)
    }

    @Test func survivesTheFile() throws {
        var settings = Settings.standard
        settings.apply(.rule(try #require(AppID("org.mozilla.firefox")), Self.web))
        settings.apply(.shortcut(try #require(Shortcut("option+b")), .workspace(Self.web)))
        settings.shortcuts[try #require(Shortcut("option+tab"))] = nil
        settings.shortcuts[try #require(Shortcut("option+return"))] = .program(
            #"~/bin/say "hi""#)
        settings.checksForUpdates = false
        let text = SettingsFile.text(settings)
        #expect(try read(text) == settings)
        #expect(text.contains(#""option+tab": null"#))
        #expect(text.contains(#""check_updates": false"#))
        #expect(text.contains(#"\"hi\""#))
    }

    @Test func theStandardFileHasEveryStandardShortcut() throws {
        let text = SettingsFile.text(.standard, over: Self.empty)
        let settings = try read(text, over: Self.empty)
        #expect(settings == .standard)
        #expect(settings.shortcuts.count == 23)
        #expect(!text.contains("check_updates"))
        #expect(SettingsFile.isPlain(Data(text.utf8)))
    }

    @Test func checkUpdatesCanBeTurnedOnOverABase() throws {
        let base = Settings(
            initialWorkspace: .first, rules: [:], shortcuts: [:], checksForUpdates: false)
        let text = SettingsFile.text(.standard, over: base)
        #expect(text.contains(#""check_updates": true"#))
        #expect(try read(text, over: base) == .standard)
    }

    @Test func readsCommentsAndTrailingCommas() throws {
        let text = """
            {
              // The browser.
              "rules": {
                "org.mozilla.firefox": "web",
              },
              "shortcuts": {
                "option+b": "workspace web",
              },
            }
            """
        let settings = try read(text)
        #expect(settings.rules.mapValues(\.name) == ["org.mozilla.firefox": "web"])
        #expect(
            settings.shortcuts[try #require(Shortcut("option+b"))]
                == Binding.command(.workspace(Self.web)))
        #expect(
            settings.shortcuts[try #require(Shortcut("option+tab"))] == Binding.command(.previous))
        #expect(!SettingsFile.isPlain(Data(text.utf8)))
    }

    @Test func theKeysAreOptional() throws {
        #expect(try read("{}") == .standard)
        #expect(try read(#"{"shortcuts":{"option+1":null}}"#).shortcuts.count == 22)
    }

    @Test(arguments: [
        #"{"rules":{"org.mozilla.firefox":"Web"}}"#,
        #"{"rules":{"a b":"web"}}"#,
        #"{"shortcuts":{"b":"workspace web"}}"#,
        #"{"shortcuts":{"option+b":"state"}}"#,
        #"{"shortcuts":{"option+b workspace":"web"}}"#,
        #"{"shortcuts":{"option+b":"dance"}}"#,
        #"{"shortcuts":{"option+return":"run"}}"#,
        #"{"shortcuts":{"option+return":"run   "}}"#,
    ])
    func refusesAMistake(_ text: String) {
        #expect(throws: SettingsFile.InvalidEntry.self) { try read(text) }
    }

    @Test(arguments: [
        ("{", "It is not valid JSON."),
        (
            #"{"rules":{},"shortcut":{}}"#,
            #"There is no setting "shortcut". The settings are `rules`, `shortcuts`, `check_updates`."#
        ),
        (
            #"{"rules":{"org.mozilla.firefox":null}}"#,
            #""rules.org.mozilla.firefox" has a value of the wrong type."#
        ),
        (
            #"{"rules":{"a.b":1},"shortcuts":{}}"#,
            #""rules.a.b" has a value of the wrong type."#
        ),
        ("[]", "It is not a JSON object."),
        (#"{"rules":{"Test.App":"web","test.app":"mail"}}"#, #""test.app" is there twice."#),
        (
            #"{"shortcuts":{"option+shift+1":null,"shift+option+1":"send 2"}}"#,
            #""option+shift+1" is there twice."#
        ),
        (
            #"{"shortcuts":{"option+b":"dance"}}"#,
            #""option+b" is not valid. A shortcut runs `workspace`, `send`, `focus`, or `run <program>`."#
        ),
        (
            #"{"shortcuts":{"option+return":"run"}}"#,
            #""option+return" is not valid. A shortcut runs `workspace`, `send`, `focus`, or `run <program>`."#
        ),
    ])
    func explainsAMistake(_ text: String, _ message: String) throws {
        let error = try #require(throws: (any Error).self) { try read(text) }
        #expect(SettingsFile.explanation(of: error).hasPrefix(message))
    }

    @Test func readsAProgram() throws {
        let settings = try read(#"{"shortcuts":{"option+return":"run   ~/bin/my-script"}}"#)
        #expect(
            settings.shortcuts[try #require(Shortcut("option+return"))]
                == Binding.program("~/bin/my-script"))
        #expect(Request.line(of: .program("~/bin/my-script")) == "run ~/bin/my-script")
    }

    @Test func aClientCannotBindAProgram() {
        #expect(throws: RequestError.programNotAllowed) { try Request("bind option+return run x") }
        #expect(throws: RequestError.programNotAllowed) { try Request("bind option+return run") }
        let body = Data(#"{"shortcut":"option+return","command":"run x"}"#.utf8)
        let http = HTTPRequest(method: "POST", path: "/bind", body: body)
        #expect(throws: RequestError.programNotAllowed) { try Request(http) }
    }

    @Test func lineOfABinding() {
        #expect(Request.line(of: .command(.workspace(Self.web))) == "workspace web")
        #expect(Request.line(of: .command(.previous)) == "workspace previous")
        #expect(Request.line(of: .program("~/bin/my-script")) == "run ~/bin/my-script")
    }
}

struct OpenAPITests {
    private static func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func describesEveryOperation() throws {
        let document = try Self.object(Data(OpenAPI.document.utf8))
        let paths = try #require(document["paths"] as? [String: [String: [String: Any]]])
        let described = Set(
            paths.flatMap { path, methods in
                methods.map { "\($1["operationId"] ?? "") \($0.uppercased()) \(path)" }
            })
        #expect(
            described == Set(Operation.allCases.map { "\($0.rawValue) \($0.method) \($0.path)" }))
    }

    @Test func describesEveryField() throws {
        let frame = WindowFrame(Frame(x: 0, y: 0, width: 1, height: 1))
        let window = StateReport.WindowReport(
            id: 1, appId: "a", app: "a", title: "a", pid: 1, workspace: "1", display: "x",
            focused: true, parked: false, setAside: false, frame: frame)
        let workspace = StateReport.WorkspaceReport(
            name: "1", display: "x", visible: true, active: true, windows: [1])
        let display = StateReport.DisplayReport(
            id: "x", name: "a", main: true, workspace: "1", frame: frame, usable: frame)
        let shown = Entry.Shown(id: "x", workspace: "1")
        let call = CallRecord(call: "a", window: 1, pid: 1, result: "ok", ms: 1)
        try expect("Frame", frame)
        try expect("Window", window)
        try expect("Call", call)
        try expect(
            "State",
            StateReport(
                active: "1", previous: "2", focused: 1, workspaces: [workspace],
                displays: [display],
                windows: [window]))
        try expect(
            "Event",
            Entry(
                seq: 1, time: .now, cause: "client", trigger: "a", result: "ok", ms: 1,
                active: "1", previous: "2", focused: 1, displays: [shown], actions: [],
                calls: [call]))
        try expect("Shown", shown)
        try expect("Workspace", workspace)
        try expect("Display", display)
        try expect("Problem", Diagnosis.Problem.notRunning)
        try expect(
            "Diagnosis",
            Diagnosis(
                ok: true, status: "managing", problems: [], windows: 0, displays: 1,
                lastCrash: .now,
                settingsFile: "/Users/you/.config/cajon/settings.json"),
            also: ["commit"])
        try expect("Diagnostics", DiagnosticsReport(text: "# cajon"))
        try expect(
            "Settings",
            SettingsReport(
                .standard, unsaved: .declared, file: "/Users/you/.config/cajon/settings.json"))
        try expect("Refusal", Refusal("standby"))
    }

    /// The commit is nil in a build without Nix, so it is not in the encoded value.
    private func expect(
        _ name: String, _ value: some Encodable, also extra: Set<String> = []
    ) throws {
        let document = try Self.object(Data(OpenAPI.document.utf8))
        let components = document["components"] as? [String: [String: [String: Any]]]
        let schema = try #require(components?["schemas"]?[name])
        let described = try #require(schema["properties"] as? [String: Any])
        #expect(
            Set(described.keys) == Set(try Self.object(JSON.line(value)).keys).union(extra),
            "\(name)")
    }

    @Test func listsTheEnums() throws {
        let document = try Self.object(Data(OpenAPI.document.utf8))
        let components = document["components"] as? [String: [String: [String: Any]]]
        let schemas = try #require(components?["schemas"])
        func values(_ schema: String, _ field: String) throws -> [String] {
            let properties = try #require(schemas[schema]?["properties"] as? [String: Any])
            let property = try #require(properties[field] as? [String: Any])
            return try #require(property["enum"] as? [String])
        }
        #expect(
            try values("Settings", "unsaved") == SettingsReport.Unsaved.allCases.map(\.rawValue))
        #expect(try values("Problem", "code") == Diagnosis.Problem.Code.allCases.map(\.rawValue))
        #expect(try values("Refusal", "error") == Refusal.Reason.allCases.map(\.rawValue))
    }
}

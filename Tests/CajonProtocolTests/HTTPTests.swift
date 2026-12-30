@testable import CajonCore
import CajonProtocol
import Foundation
import Testing

struct HTTPTests {
    private static let web = Workspace(known: "web")
    private static let window = WindowID(rawValue: 6011)
    private static let app = AppID(known: "org.mozilla.firefox")
    private static let shortcut = Shortcut(modifiers: [.option, .shift], key: "b")

    @Test(arguments: [
        Request.state, .doctor, .openapi, .events(last: nil, debug: false),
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

struct SettingsTextTests {
    @Test func survivesTheFile() throws {
        let text = SettingsText(.standard)
        let data = try JSON.line(text)
        let read = try JSON.decoder.decode(SettingsText.self, from: data)
        #expect(read.applied(to: .standard) == .standard)
    }

    @Test func oneBadEntryDoesNotLoseTheOthers() throws {
        let data = Data(
            #"{"rules":{"a":"web","b":"W"},"shortcuts":{"option+b":"dance","option+c":"focus 1"}}"#
                .utf8)
        let settings = try JSON.decoder.decode(SettingsText.self, from: data).applied(
            to: .standard)
        #expect(settings.rules.keys.sorted() == ["a"])
        #expect(settings.shortcuts.keys.map(\.name) == ["option+c"])
    }
}

struct DeclaredSettingsTests {
    private func read(_ text: String) throws -> Settings {
        try DeclaredSettings.read(Data(text.utf8))
    }

    @Test func addsToTheStandardSettings() throws {
        let settings = try read(
            #"{"rules":{"Test.App":"web"},"shortcuts":{"option+b":"workspace web","option+1":null}}"#
        )
        #expect(settings.rules.mapValues(\.name) == ["test.app": "web"])
        #expect(settings.shortcuts[try #require(Shortcut("option+b"))] != nil)
        #expect(settings.shortcuts[try #require(Shortcut("option+1"))] == nil)
        #expect(settings.shortcuts[try #require(Shortcut("option+2"))] != nil)
    }

    @Test(arguments: [
        #"{"rules":{"test.app":"Web"},"shortcuts":{}}"#,
        #"{"rules":{"a b":"web"},"shortcuts":{}}"#,
        #"{"rules":{},"shortcuts":{"b":"workspace web"}}"#,
        #"{"rules":{},"shortcuts":{"option+b":"state"}}"#,
        #"{"rules":{},"shortcuts":{"option+b workspace":"web"}}"#,
    ])
    func refusesAMistake(_ text: String) {
        #expect(throws: DeclaredSettings.InvalidEntry.self) { try read(text) }
    }

    @Test(arguments: [
        ("{", "It is not valid JSON."), (#"{"rules":{}}"#, #""shortcuts" is missing."#),
        (
            #"{"rules":{"a.b":1},"shortcuts":{}}"#,
            #""rules.a.b" has a value of the wrong type."#
        ),
        ("[]", "It is not a JSON object."),
        (
            #"{"rules":{},"shortcuts":{"option+b":"dance"}}"#,
            #""option+b" is not valid. A shortcut runs `workspace`, `send`, or `focus`."#
        ),
    ])
    func explainsAMistake(_ text: String, _ message: String) throws {
        let error = try #require(throws: (any Error).self) { try read(text) }
        #expect(DeclaredSettings.explanation(of: error).hasPrefix(message))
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
                ok: true, status: "managing", problems: [], windows: 0, displays: 1, lastCrash: .now
            ))
        try expect("Settings", SettingsReport(.standard, persistent: true))
        try expect("Refusal", Refusal("standby"))
    }

    private func expect(_ name: String, _ value: some Encodable) throws {
        let document = try Self.object(Data(OpenAPI.document.utf8))
        let components = document["components"] as? [String: [String: [String: Any]]]
        let schema = try #require(components?["schemas"]?[name])
        let described = try #require(schema["properties"] as? [String: Any])
        #expect(Set(described.keys) == Set(try Self.object(JSON.line(value)).keys), "\(name)")
    }
}

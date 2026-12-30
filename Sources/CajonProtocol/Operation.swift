import CajonCore
import Foundation

/// What a client can ask over HTTP. `OpenAPI.document` describes each one.
package enum Operation: String, CaseIterable, Sendable {
    case state, workspace, send, focus, events, doctor, diagnostics, settings, rule, bind, reload,
        openapi

    package var method: String {
        switch self {
        case .workspace, .send, .focus, .rule, .bind, .reload: "POST"
        case .state, .events, .doctor, .diagnostics, .settings, .openapi: "GET"
        }
    }

    package var path: String { self == .openapi ? "/openapi.json" : "/\(rawValue)" }
}

/// A value in the body of a request.
private enum Value: Codable {
    case text(String)
    case number(UInt32)

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(UInt32.self) {
            self = .number(number)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text): try container.encode(text)
        case .number(let number): try container.encode(number)
        }
    }
}

extension Request {
    /// Reads an HTTP request. An unknown name is refused, so a typing mistake never changes which
    /// window a command moves.
    package init(_ http: HTTPRequest) throws(RequestError) {
        let known = Operation.allCases.first { $0.path == http.path && $0.method == http.method }
        guard let operation = known else { throw .unknownOperation }
        let names: Set<String> = operation == .events ? ["last", "debug"] : []
        guard names.isSuperset(of: http.query.keys) else { throw .badRequest }
        switch operation {
        case .state: self = .state
        case .doctor: self = .doctor
        case .diagnostics: self = .diagnostics
        case .settings: self = .settings
        case .reload: self = .reload
        case .openapi: self = .openapi
        case .events:
            let debug = http.query["debug"] ?? "false"
            let last = http.query["last"].map { Int($0) ?? -1 }
            guard last ?? 0 >= 0, let isDebug = Bool(debug) else { throw .badRequest }
            self = .events(last: last, debug: isDebug)
        case .workspace:
            let body = try Request.values(http.body, names: ["workspace"])
            if case .text("previous") = body["workspace"] {
                self = .command(.previous)
            } else {
                self = .command(.workspace(try Request.workspace(body)))
            }
        case .send:
            let body = try Request.values(http.body, names: ["workspace", "window"])
            let window = body["window"] == nil ? nil : try Request.window(body)
            self = .command(.send(try Request.workspace(body), window))
        case .focus:
            let body = try Request.values(http.body, names: ["window"])
            self = .command(.focus(try Request.window(body)))
        case .rule:
            let body = try Request.values(http.body, names: ["app_id", "workspace"])
            let workspace = body["workspace"] == nil ? nil : try Request.workspace(body)
            let app = try Request.app(try Request.text("app_id", body))
            self = .change(.rule(app, workspace))
        case .bind:
            let body = try Request.values(http.body, names: ["shortcut", "command"])
            let command =
                body["command"] == nil
                ? nil : try Request.bound(try Request.text("command", body))
            let shortcut = try Request.shortcut(try Request.text("shortcut", body))
            self = .change(.shortcut(shortcut, command))
        }
    }

    /// The same request over HTTP.
    package var http: HTTPRequest {
        switch self {
        case .state: Request.http(.state)
        case .doctor: Request.http(.doctor)
        case .diagnostics: Request.http(.diagnostics)
        case .openapi: Request.http(.openapi)
        case .settings: Request.http(.settings)
        case .reload: Request.http(.reload)
        case .change(.rule(let app, let workspace)):
            Request.http(
                .rule,
                ["app_id": .text(app.name), "workspace": workspace.map { .text($0.name) }]
                    .compactMapValues(\.self))
        case .change(.shortcut(let shortcut, let command)):
            Request.http(
                .bind,
                [
                    "shortcut": .text(shortcut.name),
                    "command": command.map { .text(Request.command($0).line) },
                ].compactMapValues(\.self))
        case .events(let last, let debug):
            HTTPRequest(
                method: Operation.events.method, path: Operation.events.path,
                query: ["last": last.map { String($0) }, "debug": String(debug)]
                    .compactMapValues(\.self))
        case .command(.previous): Request.http(.workspace, ["workspace": .text("previous")])
        case .command(.workspace(let workspace)):
            Request.http(.workspace, ["workspace": .text(workspace.name)])
        case .command(.send(let workspace, let window)):
            Request.http(
                .send,
                ["workspace": .text(workspace.name), "window": window.map { .number($0.rawValue) }]
                    .compactMapValues(\.self))
        case .command(.focus(let window)):
            Request.http(.focus, ["window": .number(window.rawValue)])
        }
    }

    private static func http(_ operation: Operation, _ body: [String: Value]? = nil) -> HTTPRequest
    {
        // Text and numbers always encode.
        let data = body.flatMap { try? JSON.line($0) } ?? Data()
        return HTTPRequest(method: operation.method, path: operation.path, body: data)
    }

    private static func values(
        _ body: Data, names: Set<String>
    ) throws(RequestError) -> [String: Value] {
        guard let values = try? JSONDecoder().decode([String: Value].self, from: body),
            names.isSuperset(of: values.keys)
        else { throw .badRequest }
        return values
    }

    private static func text(
        _ name: String, _ body: [String: Value]
    ) throws(RequestError) -> String {
        guard case .text(let text) = body[name] else { throw .badRequest }
        return text
    }

    private static func workspace(_ body: [String: Value]) throws(RequestError) -> Workspace {
        let name = try text("workspace", body)
        guard let workspace = Workspace(name) else { throw .invalidWorkspace }
        return workspace
    }

    private static func window(_ body: [String: Value]) throws(RequestError) -> WindowID {
        guard case .number(let number) = body["window"] else { throw .badRequest }
        return WindowID(rawValue: number)
    }
}

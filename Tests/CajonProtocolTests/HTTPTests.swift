@testable import CajonCore
import CajonProtocol
import Foundation
import Testing

struct HTTPTests {
    private static let web = Workspace(known: "web")
    private static let window = WindowID(rawValue: 6011)

    @Test(arguments: [
        Request.state, .doctor, .openapi, .events(last: 0, debug: false),
        .events(last: 20, debug: true), .command(.previous), .command(.workspace(web)),
        .command(.send(web, nil)), .command(.send(web, window)), .command(.focus(window)),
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

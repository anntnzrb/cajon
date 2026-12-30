@testable import CajonCore
import CajonProtocol
import Testing

struct RequestTests {
    private static let web = Workspace(known: "web")
    private static let window = WindowID(rawValue: 6011)

    @Test(arguments: [
        ("state", Request.state),
        ("doctor", .doctor),
        ("diagnostics", .diagnostics),
        ("events", .events(last: nil, debug: false)),
        ("events --last 20 --debug", .events(last: 20, debug: true)),
        ("workspace web", .command(.workspace(web))),
        ("workspace previous", .command(.previous)),
        ("send web", .command(.send(web, nil))),
        ("send web --window 6011", .command(.send(web, window))),
        ("focus 6011", .command(.focus(window))),
    ])
    func reads(_ line: String, _ request: Request) throws {
        #expect(try Request(line) == request)
    }

    @Test(arguments: [
        ("", RequestError.badCommand),
        ("dance", .badCommand),
        ("state now", .badCommand),
        ("workspace", .badCommand),
        ("workspace Web", .invalidWorkspace),
        ("send previous", .invalidWorkspace),
        ("send web --window x", .badCommand),
        ("send web --window", .badCommand),
        ("focus -1", .badCommand),
        ("events --last", .badCommand),
        ("events --last -1", .badCommand),
        ("bind option+return run x", .programNotAllowed),
        ("bind option+return run", .programNotAllowed),
    ])
    func refuses(_ line: String, _ error: RequestError) {
        #expect(throws: error) { try Request(line) }
    }
}

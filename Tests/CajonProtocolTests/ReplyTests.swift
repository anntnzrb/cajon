import CajonProtocol
import Foundation
import Testing

struct ReplyTests {
    /// Clients depend on these exact lines.
    @Test func aStateIsOneLineWithTheVersion() throws {
        let report = StateReport(
            active: "web", previous: nil, focused: 7,
            workspaces: [
                .init(name: "web", display: "x", visible: true, active: true, windows: [7])
            ],
            displays: [],
            windows: [])
        let line = String(decoding: try JSON.line(report), as: UTF8.self)
        #expect(
            line == """
                {"active":"web","displays":[],"focused":7,"ok":true,"version":"\(version)","windows":[],\
                "workspaces":[{"active":true,"display":"x","name":"web","visible":true,"windows":[7]}]}

                """)
    }

    @Test func aRefusalSaysWhatToDo() throws {
        let line = String(decoding: try JSON.line(Refusal("window_not_found")), as: UTF8.self)
        #expect(
            line == """
                {"error":"window_not_found",\
                "message":"No managed window has that number. Run `cajon state`.","ok":false}

                """)
    }
}

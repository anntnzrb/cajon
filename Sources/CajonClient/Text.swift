import CajonCore
package import CajonProtocol
package import Foundation

/// The replies as text for people. Programs use `--json`, so this can change.
package enum Text {
    /// The text of one line of a reply. Empty when there is nothing to say, because the person sees
    /// on the screen what a command did.
    package static func reply(_ line: Data, to request: Request) throws -> String {
        let decoder = JSON.decoder
        let lines: [String] =
            switch request {
            case .state: state(try decoder.decode(StateReport.self, from: line))
            case .command: []
            case .settings: settings(try decoder.decode(SettingsReport.self, from: line))
            case .reload:
                reloaded(try decoder.decode(SettingsReport.self, from: line))
            case .change(let change):
                changed(change, try decoder.decode(SettingsReport.self, from: line))
            case .doctor: diagnosis(try decoder.decode(Diagnosis.self, from: line))
            case .events:
                if let entry = try? decoder.decode(Entry.self, from: line) {
                    event(entry)
                } else {
                    [active(try decoder.decode(StateReport.self, from: line))]
                }
            case .openapi: [String(decoding: line, as: UTF8.self)]
            }
        return lines.map(clean).joined(separator: "\n")
    }

    private static func active(_ report: StateReport) -> String {
        let others = report.workspaces.filter { $0.visible && !$0.active }.map(\.name)
        guard !others.isEmpty else { return "Workspace \(report.active) is on screen." }
        return "Workspace \(report.active) has the keyboard. Also on screen: "
            + "\(others.joined(separator: ", "))."
    }

    private static func state(_ report: StateReport) -> [String] {
        let displays = report.displays.map { display in
            [
                display.name, display.workspace,
                "\(Int(display.frame.width)) x \(Int(display.frame.height))"
                    + (display.main ? ", main" : ""),
            ]
        }
        let head =
            [active(report), ""] + table([["DISPLAY", "WORKSPACE", "SIZE"]] + displays) + [""]
        guard !report.windows.isEmpty else { return head + ["No windows."] }
        // By workspace. In each one, the most recently used first.
        let rows = report.workspaces.flatMap { workspace in
            report.windows.filter { $0.workspace == workspace.name }.map { window in
                [
                    String(window.id), window.workspace, place(window), window.app, window.appId,
                    window.title,
                ]
            }
        }
        return head + table([["ID", "WORKSPACE", "STATE", "APP", "APP ID", "TITLE"]] + rows)
    }

    private static func place(_ window: StateReport.WindowReport) -> String {
        if window.focused { return "focused" }
        if window.setAside { return "set aside" }
        return window.parked ? "parked" : "visible"
    }

    private static func settings(_ report: SettingsReport) -> [String] {
        func list(_ entries: [String: String]) -> [String] {
            guard !entries.isEmpty else { return ["  none"] }
            return table(entries.sorted { $0.key < $1.key }.map { ["  \($0.key)", $0.value] })
        }
        return ["Rules:"] + list(report.rules) + ["", "Shortcuts:"] + list(report.shortcuts)
            + (report.persistent ? [] : ["", temporary])
    }

    private static func reloaded(_ report: SettingsReport) -> [String] {
        func count(_ entries: [String: String], _ name: String) -> String {
            "\(entries.count) \(name)\(entries.count == 1 ? "" : "s")"
        }
        return [
            "Read the settings again: \(count(report.rules, "rule")) and "
                + "\(count(report.shortcuts, "shortcut"))."
        ]
    }

    private static let temporary =
        "A change lasts until cajon restarts or reloads, because a Nix module or `--settings` sets these."

    private static func changed(_ change: Change, _ report: SettingsReport) -> [String] {
        let text =
            switch change {
            case .rule(let app, let workspace?):
                "New windows of \(app.name) open in workspace \(workspace.name)."
            case .rule(let app, nil): "\(app.name) has no rule."
            case .shortcut(let shortcut, let command?):
                "\(shortcut.name) runs `\(Request.command(command).line)`."
            case .shortcut(let shortcut, nil): "\(shortcut.name) is not a shortcut of cajon."
            }
        return [text] + (report.persistent ? [] : [temporary])
    }

    private static func diagnosis(_ report: Diagnosis) -> [String] {
        let windows =
            "\(report.windows) window\(report.windows == 1 ? "" : "s")"
            + (report.displays > 1 ? " on \(report.displays) displays" : "")
        let status =
            switch report.status {
            case "managing" where report.problems.isEmpty: "cajon works. It manages \(windows)."
            case "managing": "cajon manages \(windows)."
            case "standby": "cajon runs, but does not manage windows."
            default: ""
            }
        let crash = report.lastCrash.map { "It crashed in the run that started at \(time($0))." }
        let problems = report.problems.flatMap { [$0.message, "  Fix: \($0.fix)", ""] }
        let end = [status, crash ?? ""].filter { !$0.isEmpty }
        return end.isEmpty ? Array(problems.dropLast()) : problems + end
    }

    private static func event(_ entry: Entry) -> [String] {
        let result = entry.result == "ok" ? "" : "  \(entry.result)"
        let actions = entry.actions.isEmpty ? "" : "  " + entry.actions.joined(separator: ", ")
        let head =
            "\(time(entry.time))  \(pad(entry.cause, 8))  \(entry.trigger)  "
            + "(workspace \(entry.active), \(entry.ms) ms)\(result)\(actions)"
        let calls = (entry.calls ?? []).map { call in
            let target = call.window.map { "window \($0)" } ?? "pid \(call.pid)"
            return "    \(call.call)  \(target)  \(call.result)  \(call.ms) ms"
        }
        return [head] + calls
    }

    /// In the time zone of the person.
    private static func time(_ date: Date) -> String {
        date.formatted(
            Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .current)
                .year().month().day().time(includingFractionalSeconds: false))
    }

    /// Columns with the same width, except the last one.
    private static func table(_ rows: [[String]]) -> [String] {
        let rows = rows.map { $0.map(clean) }
        let widths = (rows.first ?? []).indices.map { column in
            rows.map { $0[column].count }.max() ?? 0
        }
        return rows.map { row in
            zip(row, widths).dropLast().map { pad($0, $1) + "  " }.joined() + (row.last ?? "")
        }
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        text + String(repeating: " ", count: max(0, width - text.count))
    }

    /// Names and titles come from other programs, and a terminal obeys control characters.
    private static func clean(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.filter {
                    $0.properties.generalCategory != .control && !$0.properties.isBidiControl
                }))
    }
}

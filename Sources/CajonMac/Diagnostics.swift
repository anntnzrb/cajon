import AppKit
import CajonCore
import CajonProtocol
import Carbon

/// Everything that helps to find a bug, as Markdown for a report.
struct Diagnostics {
    /// GitHub refuses a report of more than 65,536 characters.
    static let limit = 60_000
    private static let logLines = 60

    let started: Date
    let settings: SettingsReport
    let diagnosis: Diagnosis
    /// `nil` while it is not managing windows.
    let state: StateReport?
    let facts: [(name: String, value: String)]
    let windows: [String]
    let apps: [String]
    let journal: [Entry]

    var text: String {
        let system = ProcessInfo.processInfo
        let all: [(name: String, value: String)] =
            [
                ("cajon", Installation.version),
                ("App", Installation.app ?? "none, a build for development"),
                ("Started by", LoginItem.isFromModule ? "a Nix module" : "the app or a person"),
                ("Runs since", started.ISO8601Format()),
                ("Now", Date.now.ISO8601Format()),
                ("macOS", system.operatingSystemVersionString),
                ("Mac", "\(System.model()), \(system.activeProcessorCount) cores"),
                (
                    "Displays have separate Spaces",
                    NSScreen.screensHaveSeparateSpaces ? "yes" : "no"
                ),
                ("Stage Manager", System.hasStageManager() ? "on" : "off"),
                ("Secure Input", System.secureInputHolder() ?? "off"),
            ] + facts
        var parts = [
            """
            # cajon diagnostics

            cajon leaves the titles of the windows out. The names of your workspaces, the IDs of \
            your apps, and your settings are here, and the log has what `init` and your own \
            programs wrote. So read it before you share it.
            """,
            all.map { "- \($0.name): \($0.value)" }.joined(separator: "\n"),
            section("Problems", "What `cajon doctor --json` says", [line(diagnosis)]),
            section("Settings", "The rules and the shortcuts that apply now", [line(settings)]),
            section("State", "Without titles", [state.map(line) ?? "It manages no windows."]),
            section("Windows", "Where macOS shows each window, and where it returns to", windows),
            section("Apps", "How cajon talks to each app", apps),
            section(
                "Crashes", "The newest reports in ~/Library/Logs/DiagnosticReports", Self.crashes()),
            section("Log", "The end of ~/Library/Logs/cajon.log", Self.log()),
        ]
        parts.append(events(room: Self.limit - parts.reduce(0) { $0 + $1.count + 2 }))
        let text = Self.withoutHome(parts.joined(separator: "\n\n")) + "\n"
        guard text.count > Self.limit else { return text }
        // For example because a shortcut runs a very long line.
        return text.prefix(Self.limit - 100)
            + "\n````\n\nThe rest is cut, because it is too long.\n"
    }

    /// As many of the last changes as fit, the oldest first.
    private func events(room: Int) -> String {
        var left = room - 300
        var lines: [String] = []
        for entry in journal.reversed() {
            let line = line(entry)
            left -= line.count + 1
            guard left > 0 else { break }
            lines.append(line)
        }
        return section(
            "Events",
            "The last \(lines.count) of \(journal.count), with each call to macOS. The rest is in "
                + "journal.jsonl", lines.reversed())
    }

    private func section(_ title: String, _ note: String, _ lines: [String]) -> String {
        // A longer fence, because the log can have one.
        "## \(title)\n\n\(note):\n\n````text\n"
            + (lines.isEmpty ? "none" : lines.joined(separator: "\n")) + "\n````"
    }

    private func line(_ value: some Encodable) -> String {
        guard let data = try? JSON.line(value) else { return "It cannot be encoded." }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    /// The name of the person is in the path of the home folder.
    static func withoutHome(_ text: String) -> String {
        text.replacing(URL.homeDirectory.path, with: "~")
    }

    /// What a file is, without its contents.
    static func describe(_ file: URL) -> String {
        let files = FileManager.default
        guard let values = try? files.attributesOfItem(atPath: file.path) else {
            return "\(file.path), which does not exist"
        }
        let link = try? files.destinationOfSymbolicLink(atPath: file.path)
        let target = link.map { ", a link to \($0)" } ?? ""
        let mode = (values[.posixPermissions] as? Int).map { String($0, radix: 8) } ?? "?"
        return "\(file.path)\(target), mode \(mode)"
            + (files.isExecutableFile(atPath: file.path) ? ", executable" : "")
    }

    static func describe(_ frame: Frame?) -> String {
        guard let frame else { return "unknown" }
        // An app can report anything, and a conversion to an integer could end the program.
        return [frame.x, frame.y, frame.width, frame.height]
            .map { $0.formatted(.number.precision(.fractionLength(0)).grouping(.never)) }
            .joined(separator: " ")
    }

    private static func crashes() -> [String] {
        let folder = URL.libraryDirectory.appending(path: "Logs/DiagnosticReports")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix("cajon") }.sorted().suffix(5)
    }

    private static func log() -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: LoginItem.log) else { return [] }
        defer { try? handle.close() }
        // Only the end, because a program of the person can write a lot.
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 20_000 ? size - 20_000 : 0)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").suffix(logLines)
            .map { String($0.prefix(400)) }
    }
}

extension System {
    /// Such as `Mac16,12`.
    static func model() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        var size = bytes.count
        // The size matches the buffer.
        guard unsafe sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// Such as `com.apple.keylayout.US`. Without a desktop session this can wait forever, because
    /// macOS asks its clipboard for it.
    static func keyboardLayout() -> String? {
        guard let source = unsafe TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            // Swift 6 refuses the constant for this key, because it is a mutable global.
            let value = unsafe TISGetInputSourceProperty(
                source, "TISPropertyInputSourceID" as CFString)
        else { return nil }
        // The header says that this property is a text that the source owns.
        return unsafe Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }
}

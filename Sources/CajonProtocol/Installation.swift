package import Foundation

/// The app that this program is in. A build without Nix has none.
package enum Installation {
    /// The folder with the program.
    package static let programs: URL? = Bundle.main.executableURL?.resolvingSymlinksInPath()
        .deletingLastPathComponent()

    /// `Contents` of the app, also when a link outside of it started the program.
    private static let contents: URL? = {
        guard let programs, programs.lastPathComponent == "MacOS" else { return nil }
        return programs.deletingLastPathComponent()
    }()

    private struct Values: Decodable {
        let commit: String?

        private enum CodingKeys: String, CodingKey {
            case commit = "CajonCommit"
        }
    }

    /// The path of the app.
    package static let app: String? = contents?.deletingLastPathComponent().path

    /// Whether macOS runs a downloaded app from a temporary folder, which is gone later.
    package static func isTemporary(_ app: String) -> Bool { app.contains("/AppTranslocation/") }

    /// The commit that the program was built from, such as `1b30a04`, or `1b30a04-dirty` with
    /// changes that are not in a commit.
    package static let commit: String? = {
        guard let file = contents?.appending(path: "Info.plist"),
            let data = try? Data(contentsOf: file),
            let values = try? PropertyListDecoder().decode(Values.self, from: data),
            let commit = values.commit, !commit.isEmpty
        else { return nil }
        return commit
    }()

    /// The version and the commit, such as `0.2.0 (1b30a04)`.
    package static let version =
        CajonProtocol.version + (commit.map { " (\($0))" } ?? "")

    /// The documents of this version, inside the app.
    package static let documents: String? = {
        guard let folder = contents?.appending(path: "Resources/docs"),
            FileManager.default.fileExists(atPath: folder.path)
        else { return nil }
        return folder.path
    }()

    /// A page about this version. `main` can already describe another one.
    package static func page(_ path: String) -> String {
        let commit = commit?.split(separator: "-").first.map(String.init) ?? "main"
        return "https://github.com/anntnzrb/cajon/blob/\(commit)/\(path)"
    }
}

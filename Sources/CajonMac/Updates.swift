import CajonProtocol
import Foundation

/// Asks once a day whether there is a newer version. It only says so.
final class Updates {
    /// The newer version, such as `0.3.0`. `nil` when there is none, or when nobody could ask.
    private(set) var newer: String?

    private let current: String
    private let latest: @MainActor () async throws -> String
    /// When the next ask is due.
    private var nextDue: ContinuousClock.Instant
    /// Changes when asking is not allowed, so an answer from before is dropped.
    private var epoch = 0
    /// True while a request is in flight.
    private var isAsking = false
    /// True after a failure was logged, until the next success.
    private var reportedFailure = false

    /// - Parameters:
    ///   - current: The version of this program.
    ///   - latest: Asks for the tag of the last release, such as `v0.3.0`. A test passes its own.
    init(
        current: String,
        latest: @escaping @MainActor () async throws -> String = Updates.latestRelease
    ) {
        self.current = current
        self.latest = latest
        nextDue = ContinuousClock.now.advanced(by: .seconds(30))
    }

    /// Call it often. It asks at most once a day, for the first time 30 seconds after the start.
    /// After a failure it tries again in an hour.
    /// With `isAllowed` false it never asks, and forgets `newer`.
    func checkIfDue(isAllowed: Bool, now: ContinuousClock.Instant = .now) {
        guard isAllowed else {
            epoch &+= 1
            newer = nil
            return
        }
        guard !isAsking, now >= nextDue else { return }
        isAsking = true
        let epoch = epoch
        nextDue = now.advanced(by: .seconds(86_400))
        Task { [weak self] in
            guard let self else { return }
            defer { self.isAsking = false }
            do {
                let tag = try await self.latest()
                guard self.epoch == epoch else { return }
                self.newer = Updates.newer(tag, than: self.current)
                self.reportedFailure = false
            } catch {
                guard self.epoch == epoch else { return }
                self.nextDue = now.advanced(by: .seconds(3_600))
                guard !self.reportedFailure else { return }
                Log.warning("cannot ask for the latest version: \(error)")
                self.reportedFailure = true
            }
        }
    }

    /// `0.3.0` when the tag is a newer version than `current`, otherwise nil.
    nonisolated static func newer(_ tag: String, than current: String) -> String? {
        guard let candidate = Version(tag), let installed = Version(current),
            candidate > installed
        else { return nil }
        return "\(candidate.major).\(candidate.minor).\(candidate.patch)"
    }

    /// The tag of the last release, such as `v0.3.0`.
    static func latestRelease() async throws -> String {
        guard
            let address = URL(
                string: "https://api.github.com/repos/anntnzrb/cajon/releases/latest")
        else { throw Failure.address }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: address)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("cajon", forHTTPHeaderField: "User-Agent")
        // URLSession adds the languages of the user otherwise.
        request.setValue("*", forHTTPHeaderField: "Accept-Language")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.reply }
        guard http.statusCode == 200 else { throw Failure.status(http.statusCode) }
        return try JSONDecoder().decode(Release.self, from: data).tag
    }
}

/// Why GitHub gave no tag.
private enum Failure: Error {
    case address
    case reply
    case status(Int)
}

/// The one field of a release that cajon reads.
private struct Release: Decodable {
    let tag: String

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
    }
}

/// Three numbers, such as `1.2.3`, with an optional leading `v`.
private nonisolated struct Version: Comparable {
    let major: Int
    let minor: Int
    let patch: Int

    init?(_ text: String) {
        let body = text.hasPrefix("v") ? text.dropFirst() : text[...]
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
            let major = Version.number(parts[0]),
            let minor = Version.number(parts[1]),
            let patch = Version.number(parts[2])
        else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    static func < (lhs: Version, rhs: Version) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    /// Only ASCII digits, and only a value that fits in `Int`.
    private static func number(_ part: Substring) -> Int? {
        guard !part.isEmpty else { return nil }
        let zero = UInt8(ascii: "0")
        let nine = UInt8(ascii: "9")
        var value = 0
        for character in part {
            guard let ascii = character.asciiValue, ascii >= zero, ascii <= nine else {
                return nil
            }
            let (timesTen, overflow) = value.multipliedReportingOverflow(by: 10)
            guard !overflow else { return nil }
            let (sum, carry) = timesTen.addingReportingOverflow(Int(ascii - zero))
            guard !carry else { return nil }
            value = sum
        }
        return value
    }
}

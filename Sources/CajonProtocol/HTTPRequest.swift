import CFNetwork
package import Foundation

/// An HTTP request, as both sides see it.
package struct HTTPRequest: Equatable, Sendable {
    package let method: String
    package let path: String
    package let query: [String: String]
    package let body: Data

    package init(method: String, path: String, query: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
    }

    /// Reads the bytes that arrived so far. `nil` means that more must arrive.
    package static func read(_ data: Data) throws(RequestError) -> HTTPRequest? {
        // Text that is not HTTP would otherwise wait forever for its headers.
        if let end = data.firstIndex(of: UInt8(ascii: "\n")),
            !String(decoding: data[..<end], as: UTF8.self).contains(" HTTP/1.")
        {
            throw .badRequest
        }
        guard !data.isEmpty else { return nil }
        // Every `Create` and `Copy` function gives its caller one reference to release.
        let message = unsafe CFHTTPMessageCreateEmpty(nil, true).takeRetainedValue()
        let isAccepted = unsafe data.withUnsafeBytes { bytes in
            // The pointer and the count describe the same bytes.
            unsafe bytes.withMemoryRebound(to: UInt8.self) { bytes in
                guard let start = bytes.baseAddress else { return false }
                return unsafe CFHTTPMessageAppendBytes(message, start, bytes.count)
            }
        }
        guard isAccepted else { throw .badRequest }
        guard CFHTTPMessageIsHeaderComplete(message) else { return nil }
        guard
            let method = unsafe CFHTTPMessageCopyRequestMethod(message)?.takeRetainedValue()
                as String?,
            let url = unsafe CFHTTPMessageCopyRequestURL(message)?.takeRetainedValue() as URL?,
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
            header("Transfer-Encoding", of: message) == nil,
            let length = Int(header("Content-Length", of: message) ?? "0"), length >= 0
        else { throw .badRequest }
        let body = unsafe CFHTTPMessageCopyBody(message)?.takeRetainedValue() as Data? ?? Data()
        guard body.count >= length else { return nil }
        let query = (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        return HTTPRequest(
            method: method, path: parts.path, query: Dictionary(query) { _, last in last },
            body: Data(body.prefix(length)))
    }

    /// The bytes to send.
    package var data: Data {
        var parts = URLComponents()
        parts.path = path
        if !query.isEmpty {
            parts.queryItems = query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        let head = """
            \(method) \(parts.string ?? path) HTTP/1.1\r
            Host: cajon\r
            Content-Type: application/json\r
            Content-Length: \(body.count)\r
            Connection: close\r
            \r

            """
        return Data(head.utf8) + body
    }

    private static func header(_ name: String, of message: CFHTTPMessage) -> String? {
        unsafe CFHTTPMessageCopyHeaderFieldValue(message, name as CFString)?.takeRetainedValue()
            as String?
    }
}

/// The first part of a response. The connection closes after each response.
package enum HTTPResponse {
    /// Without a length, the body lasts until the connection closes. The words after the status
    /// are optional in HTTP.
    package static func head(status: Int, length: Int?, isLines: Bool = false) -> Data {
        let type = isLines ? "application/x-ndjson" : "application/json"
        let size = length.map { "Content-Length: \($0)\r\n" } ?? ""
        return Data(
            "HTTP/1.1 \(status) \r\nContent-Type: \(type)\r\n\(size)Connection: close\r\n\r\n"
                .utf8)
    }

    /// Splits the head from the start of the body, once the whole head has arrived.
    package static func split(_ data: Data) -> (status: Int, length: Int?, body: Data)? {
        guard let end = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
        let line = String(decoding: data[..<end.lowerBound].prefix(64), as: UTF8.self)
        let words = line.split(separator: " ")
        guard words.count > 1, let status = Int(words[1]) else { return nil }
        let length = String(decoding: data[..<end.lowerBound], as: UTF8.self)
            .split(separator: "\r\n").map { $0.lowercased() }
            .first { $0.hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) }
        return (status, length, Data(data[end.upperBound...]))
    }
}

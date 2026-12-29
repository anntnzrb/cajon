import Foundation

/// A failed socket call.
struct SocketError: Error, CustomStringConvertible {
    let call: String
    let code: Int32

    /// Reads the reason of the last call at once, before another call replaces it.
    init(_ call: String) {
        self.call = call
        code = errno
    }

    init(_ call: String, code: Int32) {
        self.call = call
        self.code = code
    }

    // The C string is static or valid until the next call on this thread.
    var description: String { "\(call): \(unsafe String(cString: strerror(code)))" }
}

/// The few socket calls that both sides share.
enum LocalSocket {
    static func connect(to path: String) throws(SocketError) -> Int32 {
        let descriptor = try open()
        guard unsafe withAddress(path, { unsafe Darwin.connect(descriptor, $0, $1) }) == 0 else {
            let error = SocketError("connect")
            close(descriptor)
            throw error
        }
        return descriptor
    }

    static func listen(at path: String) throws(SocketError) -> Int32 {
        let descriptor = try open()
        unsafe unlink(path)
        // Without this, the file could be open to others until `chmod` runs.
        let mask = umask(0o177)
        let bound = unsafe withAddress(path, { unsafe bind(descriptor, $0, $1) })
        let error = SocketError("bind")
        umask(mask)
        guard bound == 0 else {
            close(descriptor)
            throw error
        }
        guard Darwin.listen(descriptor, 16) == 0 else {
            let error = SocketError("listen")
            close(descriptor)
            throw error
        }
        return descriptor
    }

    /// Waits for the next bytes, and returns `nil` at the end.
    ///
    /// `FileHandle.read(upToCount:)` waits until the count is complete, which delays an event.
    static func receive(from descriptor: Int32) throws(SocketError) -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        // The count matches the buffer.
        let count = unsafe Darwin.read(descriptor, &buffer, buffer.count)
        guard count >= 0 else { throw SocketError("read") }
        return count == 0 ? nil : Data(buffer.prefix(count))
    }

    private static func open() throws(SocketError) -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw SocketError("socket") }
        var on: Int32 = 1
        // A client that leaves early must not end the program. The size matches the value.
        _ = unsafe setsockopt(
            descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return descriptor
    }

    private static func withAddress(
        _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        // One byte stays zero to end the string.
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            errno = ENAMETOOLONG
            return -1
        }
        // The count was checked, and the pointers are used only inside the closures.
        withUnsafeMutableBytes(of: &address.sun_path) { unsafe $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) { pointer in
            unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}

/// Accepts clients of the same user, and reads one line from each.
final class ControlServer {
    private let path: String
    private let descriptor: Int32
    private let source: any DispatchSourceRead
    private var clients: [Int32: ControlClient] = [:]
    private let answer: (String, ControlClient) -> Void

    /// Fails when another manager already answers at this path.
    init(path: String, answer: @escaping (String, ControlClient) -> Void) throws(SocketError) {
        if let other = try? LocalSocket.connect(to: path) {
            close(other)
            throw SocketError("bind", code: EADDRINUSE)
        }
        self.path = path
        self.answer = answer
        descriptor = try LocalSocket.listen(at: path)
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.accept() }
        }
        source.activate()
    }

    /// Sends one line to every client that follows the events.
    func broadcast(_ line: (_ debug: Bool) -> Data) {
        for client in clients.values {
            guard let debug = client.followsWithDebug else { continue }
            client.send(line(debug))
        }
    }

    func stop() {
        source.cancel()
        for client in clients.values { client.close() }
        unsafe unlink(path)
    }

    private func accept() {
        // Neither pointer is needed, because the user ID is read below.
        let client = Darwin.accept(descriptor, nil, nil)
        guard client >= 0 else { return }
        var user: uid_t = 0
        var group: gid_t = 0
        guard unsafe getpeereid(client, &user, &group) == 0, user == getuid() else {
            close(client)
            return
        }
        _ = fcntl(client, F_SETFL, O_NONBLOCK)
        clients[client] = ControlClient(descriptor: client) { [weak self] line, client in
            self?.answer(line, client)
        } closed: { [weak self] in
            self?.clients[client] = nil
        }
    }
}

/// One connected client.
final class ControlClient {
    /// A client that falls this far behind is disconnected, so it cannot use up memory.
    private static let outputLimit = 4_000_000
    private static let inputLimit = 4_096

    private let descriptor: Int32
    private let reader: any DispatchSourceRead
    private let writer: any DispatchSourceWrite
    /// The writer runs only while macOS cannot take more data.
    private var isWriterSuspended = true
    private var input = Data()
    private var output = Data()
    private var isFinished = false
    private var isClosed = false
    private var hasAsked = false
    private let received: (String, ControlClient) -> Void
    private let closed: () -> Void
    /// Set for a client that follows the events. The value says whether it wants the calls.
    private(set) var followsWithDebug: Bool?

    init(
        descriptor: Int32, received: @escaping (String, ControlClient) -> Void,
        closed: @escaping () -> Void
    ) {
        self.descriptor = descriptor
        self.received = received
        self.closed = closed
        reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        writer = DispatchSource.makeWriteSource(fileDescriptor: descriptor, queue: .main)
        reader.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        writer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.flush() } }
        reader.activate()
    }

    /// Sends the last line, and closes when it has left.
    func finish(_ data: Data) {
        isFinished = true
        send(data)
    }

    func follow(debug: Bool) {
        followsWithDebug = debug
    }

    func send(_ data: Data) {
        guard !isClosed else { return }
        output.append(data)
        guard output.count <= Self.outputLimit else {
            close()
            return
        }
        flush()
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        reader.cancel()
        writer.cancel()
        // A suspended source must be resumed before it is released.
        if isWriterSuspended { writer.resume() }
        Darwin.close(descriptor)
        closed()
    }

    private func read() {
        var buffer = [UInt8](repeating: 0, count: Self.inputLimit)
        // The count matches the buffer.
        let count = unsafe Darwin.read(descriptor, &buffer, buffer.count)
        guard count > 0 else {
            if count < 0, errno == EAGAIN { return }
            close()
            return
        }
        guard !hasAsked else { return }
        input.append(contentsOf: buffer.prefix(count))
        guard let end = input.firstIndex(of: UInt8(ascii: "\n")) else {
            if input.count >= Self.inputLimit { close() }
            return
        }
        hasAsked = true
        received(String(decoding: input[..<end], as: UTF8.self), self)
    }

    private func flush() {
        while !output.isEmpty {
            let count = unsafe output.withUnsafeBytes { bytes in
                // The pointer and the count describe the same bytes.
                unsafe write(descriptor, bytes.baseAddress, bytes.count)
            }
            guard count > 0 else {
                guard errno == EAGAIN else {
                    close()
                    return
                }
                if isWriterSuspended {
                    isWriterSuspended = false
                    writer.resume()
                }
                return
            }
            output.removeFirst(count)
        }
        if !isWriterSuspended {
            isWriterSuspended = true
            writer.suspend()
        }
        if isFinished { close() }
    }
}

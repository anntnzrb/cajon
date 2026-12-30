import CajonProtocol
import Foundation

/// Accepts clients of the same user, and reads one HTTP request from each.
final class ControlServer {
    private let path: String
    /// Locked while this manager runs, so two that start together cannot both win.
    private let lock: Int32
    private let descriptor: Int32
    private let source: any DispatchSourceRead
    private var clients: [Int32: ControlClient] = [:]
    typealias Answer = (Result<Request, RequestError>, ControlClient) -> Void
    private let answer: Answer

    /// Fails with `EADDRINUSE` when another manager owns this path.
    init(path: String, answer: @escaping Answer) throws(SocketError) {
        let lock = unsafe open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw SocketError("open") }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno == EWOULDBLOCK ? EADDRINUSE : errno
            close(lock)
            throw SocketError("flock", code: code)
        }
        do {
            // The lock is free, so a socket that is still there belongs to nobody.
            descriptor = try LocalSocket.listen(at: path)
        } catch {
            close(lock)
            throw error
        }
        self.lock = lock
        self.path = path
        self.answer = answer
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
        close(lock)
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
        var process: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        // Without an answer, 0 belongs to no program. The size matches the value.
        _ = unsafe getsockopt(client, SOL_LOCAL, LOCAL_PEERPID, &process, &size)
        clients[client] = ControlClient(descriptor: client, process: process) {
            [weak self] request, client in
            self?.answer(request, client)
        } closed: { [weak self] in
            self?.clients[client] = nil
        }
    }
}

/// One connected client.
final class ControlClient {
    /// A client that falls this far behind is disconnected, so it cannot use up memory.
    private static let outputLimit = 4_000_000
    private static let inputLimit = 16_384

    let descriptor: Int32
    /// The program that asks.
    let process: pid_t
    private let reader: any DispatchSourceRead
    private let writer: any DispatchSourceWrite
    /// The writer runs only while macOS cannot take more data.
    private var isWriterSuspended = true
    private var input = Data()
    private var output = Data()
    private var isFinished = false
    private var isClosed = false
    private var hasAsked = false
    private let received: ControlServer.Answer
    private let closed: () -> Void
    /// Set for a client that follows the events. The value says whether it wants the calls.
    private(set) var followsWithDebug: Bool?

    init(
        descriptor: Int32, process: pid_t, received: @escaping ControlServer.Answer,
        closed: @escaping () -> Void
    ) {
        self.descriptor = descriptor
        self.process = process
        self.received = received
        self.closed = closed
        reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        writer = DispatchSource.makeWriteSource(fileDescriptor: descriptor, queue: .main)
        reader.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        writer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.flush() } }
        // macOS ends the program when the descriptor closes before both sources have let go of it.
        let watching = DispatchGroup()
        for source in [reader, writer] as [any DispatchSourceProtocol] {
            watching.enter()
            source.setCancelHandler { watching.leave() }
        }
        watching.notify(queue: .main) { Darwin.close(descriptor) }
        reader.activate()
    }

    /// Sends the whole response, and closes when it has left.
    func finish(_ body: Data, status: Int = 200, isLines: Bool = false) {
        isFinished = true
        send(HTTPResponse.head(status: status, length: body.count, isLines: isLines) + body)
    }

    /// Starts a response that lasts until one side closes.
    func startStream() {
        send(HTTPResponse.head(status: 200, length: nil, isLines: true))
    }

    func follow(debug: Bool) {
        followsWithDebug = debug
    }

    func send(_ data: Data) {
        guard !isClosed else { return }
        output.append(data)
        guard isFinished || output.count <= Self.outputLimit else {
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
        // A suspended source must be resumed before it is released, and to be cancelled.
        if isWriterSuspended { writer.resume() }
        closed()
    }

    private func read() {
        var buffer = [UInt8](repeating: 0, count: Self.inputLimit)
        // The count matches the buffer.
        let count = unsafe Darwin.read(descriptor, &buffer, buffer.count)
        guard count > 0 else {
            if count < 0, errno == EAGAIN { return }
            // It has nothing more to say, and still reads the reply.
            if count == 0, isFinished {
                reader.cancel()
                return
            }
            close()
            return
        }
        guard !hasAsked else { return }
        input.append(contentsOf: buffer.prefix(count))
        let request: Result<Request, RequestError>
        do {
            guard let http = try HTTPRequest.read(input) else {
                if input.count >= Self.inputLimit { close() }
                return
            }
            request = .success(try Request(http))
        } catch {
            request = .failure(error)
        }
        hasAsked = true
        received(request, self)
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

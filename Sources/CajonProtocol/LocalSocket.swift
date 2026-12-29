package import Foundation

/// A failed socket call.
package struct SocketError: Error, CustomStringConvertible {
    let call: String
    package let code: Int32

    /// Reads the reason of the last call at once, before another call replaces it.
    package init(_ call: String) {
        self.call = call
        code = errno
    }

    package init(_ call: String, code: Int32) {
        self.call = call
        self.code = code
    }

    // The C string is static or valid until the next call on this thread.
    package var description: String { "\(call): \(unsafe String(cString: strerror(code)))" }
}

/// The few socket calls that both sides share.
package enum LocalSocket {
    package static var standardDirectory: URL {
        .applicationSupportDirectory.appending(path: "cajon")
    }

    package static func path(in directory: URL) -> String {
        directory.appending(path: "control.sock").path(percentEncoded: false)
    }

    package static func connect(to path: String) throws(SocketError) -> Int32 {
        let descriptor = try open()
        guard unsafe withAddress(path, { unsafe Darwin.connect(descriptor, $0, $1) }) == 0 else {
            let error = SocketError("connect")
            close(descriptor)
            throw error
        }
        return descriptor
    }

    package static func listen(at path: String) throws(SocketError) -> Int32 {
        var existing = stat()
        // The pointer is used only during the call.
        if unsafe lstat(path, &existing) == 0 {
            guard existing.st_mode & S_IFMT == S_IFSOCK else {
                throw SocketError("bind", code: EEXIST)
            }
            unsafe unlink(path)
        }
        let descriptor = try open()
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
    package static func receive(from descriptor: Int32) throws(SocketError) -> Data? {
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

import Foundation
import PlayerEngine

/// A file of a server, read through the Go backend straight into the
/// player's buffers. The backend keeps the connection, reads ahead and
/// caches; readers of the same file share all of it.
///
/// The connection is made at the first read, so making one never blocks.
nonisolated final class GoByteSource: ByteSource, @unchecked Sendable {
    private let server: String
    private let path: String
    private let known: Int64
    private let lock = NSLock()
    private var handle: Int64
    private var opening = false
    private var closed = false
    private var failure: String?

    /// `size` when it is known already (a file of a disc folder).
    init(server: String, path: String, size: Int64 = -1) {
        self.server = server
        self.path = path
        known = size
        handle = 0
    }

    private init(server: String, path: String, size: Int64, handle: Int64) {
        self.server = server
        self.path = path
        known = size
        self.handle = handle
    }

    /// Opens the file. Blocks; throws what the server said.
    static func open(server: String, path: String) throws -> GoByteSource {
        var size: Int64 = 0
        let h = try openHandle(server, path, &size)
        return GoByteSource(server: server, path: path, size: size, handle: h)
    }

    private static func openHandle(_ server: String, _ path: String, _ size: inout Int64) throws -> Int64 {
        var fail: UnsafeMutablePointer<CChar>?
        let h = server.withCString { s in
            path.withCString { p in
                MPGOpen(UnsafeMutablePointer(mutating: s), UnsafeMutablePointer(mutating: p), &size, &fail)
            }
        }
        if let fail {
            defer { MPGFree(fail) }
            throw Backend.Failure(message: String(cString: fail))
        }
        return h
    }

    var size: Int64 { known }

    /// What the server said when a read failed, for people.
    var failureText: String? { lock.withLock { failure } }

    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) -> Int {
        guard let base = buffer.baseAddress, buffer.count > 0 else { return 0 }
        lock.lock()
        if closed { lock.unlock(); return -1 }
        var h = handle
        lock.unlock()
        if h == 0 {
            var size: Int64 = 0
            do { h = try Self.openHandle(server, path, &size) } catch {
                lock.withLock { failure = error.localizedDescription }
                return -1
            }
            lock.lock()
            if closed { lock.unlock(); MPGClose(h); return -1 }
            handle = h
            lock.unlock()
        }
        let n = MPGRead(h, base, Int64(buffer.count), offset)
        if n == -1, let text = MPGReadError(h) {
            lock.withLock { failure = String(cString: text) }
            MPGFree(text)
        }
        return Int(n)
    }

    func cancel() {
        let h = lock.withLock { handle }
        if h != 0 { MPGCancel(h) }
    }

    func close() {
        lock.lock()
        let h = handle
        closed = true
        handle = 0
        lock.unlock()
        if h != 0 { MPGClose(h) }
    }

    func makeIndependent() -> (any ByteSource)? {
        let h = lock.withLock { closed ? -1 : handle }
        if h < 0 { return nil }
        if h == 0 { return GoByteSource(server: server, path: path, size: known) }
        let fork = MPGFork(h)
        return fork == 0 ? nil : GoByteSource(server: server, path: path, size: known, handle: fork)
    }

    deinit { if handle != 0 { MPGClose(handle) } }
}

/// A Blu-ray folder on a server (or on the phone), its files read the same way.
nonisolated final class GoDiscFolder: DiscFolder, @unchecked Sendable {
    private let server: String
    private let entries: [String: API.HostDiscFile]
    let files: [DiscFile]

    init(server: String, files list: [API.HostDiscFile]) {
        self.server = server
        entries = Dictionary(list.map { ($0.rel, $0) }, uniquingKeysWith: { a, _ in a })
        files = list.map { DiscFile(path: $0.rel, size: Int64($0.size)) }
    }

    func open(_ path: String) -> (any ByteSource)? {
        entries[path].map { GoByteSource(server: server, path: $0.path, size: Int64($0.size)) }
    }

    func close() {}
}

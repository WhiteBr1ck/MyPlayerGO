import AetherEngine
import Foundation

/// Holds a `ByteSource` for as long as a film is loaded. The engine opens and closes
/// readers over it as it likes (a track switch, a reload); the source itself is closed
/// once, when the film goes.
///
/// It also makes `cancel()` safe. A source only wakes a read that already waits, so a
/// cancel that comes just before the read starts to wait would be lost and the read
/// would wait on. So the cancel is repeated until that read has come back.
final class SourceLease: @unchecked Sendable {
    private let source: any ByteSource
    private let condition = NSCondition()
    /// The read under way: who asked, and which one it is.
    private var owner: ObjectIdentifier?
    private var serial = 0
    private var cancelled = false
    private var wakesBegun = 0
    private var wakesDone = 0
    private var retired = false
    private var closed = false

    private(set) var bytesRead: Int64 = 0
    private var _lastError: Int?

    let size: Int64

    init(_ source: any ByteSource) {
        self.source = source
        size = source.size
    }

    /// The last value below zero the source gave for a read nobody had cancelled.
    var lastError: Int? { condition.withLock { _lastError } }
    var totalBytesRead: Int64 { condition.withLock { bytesRead } }

    static let cancelledRead = -1
    static let failedRead = -5  // EIO

    func read(_ buffer: UnsafeMutableRawBufferPointer, at offset: Int64, for reader: SourceReader) -> Int {
        condition.lock()
        while owner != nil, !retired, !reader.isStopped { condition.wait() }
        guard !retired, !reader.isStopped else {
            condition.unlock()
            return Self.cancelledRead
        }
        owner = ObjectIdentifier(reader)
        serial += 1
        cancelled = false
        while true {
            let doneBefore = wakesDone
            condition.unlock()
            let n = source.read(into: buffer, at: offset)
            condition.lock()
            // Woken by a cancel meant for the read before this one: once more.
            if n < 0, !cancelled, !retired, wakesDone != doneBefore || wakesBegun != wakesDone { continue }
            owner = nil
            let result: Int
            if n > 0 { bytesRead += Int64(n) }
            if cancelled || retired {
                result = Self.cancelledRead
            } else if n < 0 {
                _lastError = n
                result = Self.failedRead
            } else {
                _lastError = nil
                result = n
            }
            let close = retired && !closed
            if close { closed = true }
            condition.broadcast()
            condition.unlock()
            if close { source.close() }
            return result
        }
    }

    /// Ends the read of this reader, if it is under way.
    func cancel(for reader: SourceReader) {
        condition.lock()
        condition.broadcast()
        guard owner == ObjectIdentifier(reader), !cancelled else {
            condition.unlock()
            return
        }
        cancelled = true
        let read = serial
        condition.unlock()
        wake(read)
    }

    private func wake(_ read: Int) {
        guard wakeOnce(read) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var pause: UInt32 = 1000
            while true {
                usleep(pause)
                pause = min(pause * 2, 50_000)
                guard wakeOnce(read) else { return }
            }
        }
    }

    private func wakeOnce(_ read: Int) -> Bool {
        condition.lock()
        let waiting = owner != nil && serial == read
        if waiting { wakesBegun += 1 }
        condition.unlock()
        guard waiting else { return false }
        source.cancel()
        condition.withLock { wakesDone += 1 }
        return true
    }

    /// The film is gone: ends every read and closes the source once the last is back.
    func retire() {
        condition.lock()
        guard !retired else {
            condition.unlock()
            return
        }
        retired = true
        let busy = owner != nil
        let read = serial
        if !busy { closed = true }
        condition.broadcast()
        condition.unlock()
        if busy { wake(read) } else { source.close() }
    }

    func makeIndependent() -> SourceLease? {
        guard !condition.withLock({ retired }), let copy = source.makeIndependent() else { return nil }
        return SourceLease(copy)
    }

    deinit { if !closed { source.close() } }
}

/// The engine's view of a `ByteSource`: a cursor over it.
final class SourceReader: IOReader, @unchecked Sendable {
    private let lease: SourceLease
    /// This reader made the lease and ends it.
    private let ownsLease: Bool
    private let lock = NSLock()
    private var cursor: Int64 = 0
    private var stopped = false
    let discImageProbeEnabled: Bool

    init(lease: SourceLease, ownsLease: Bool = false, mayBeDisc: Bool) {
        self.lease = lease
        self.ownsLease = ownsLease
        discImageProbeEnabled = mayBeDisc
    }

    var isStopped: Bool { lock.withLock { stopped } }

    func read(_ buffer: UnsafeMutablePointer<UInt8>?, size: Int32) -> Int32 {
        guard let buffer, size > 0 else { return Int32(SourceLease.cancelledRead) }
        lock.lock()
        let at = cursor
        let gone = stopped
        lock.unlock()
        if gone { return Int32(SourceLease.cancelledRead) }
        let total = lease.size
        if total >= 0, at >= total { return 0 }
        let n = lease.read(UnsafeMutableRawBufferPointer(start: buffer, count: Int(size)), at: at, for: self)
        guard n > 0 else { return Int32(clamping: n) }
        lock.lock()
        // A seek during the read has the last word.
        if cursor == at { cursor = at + Int64(n) }
        lock.unlock()
        return Int32(n)
    }

    func seek(offset: Int64, whence: Int32) -> Int64 {
        let total = lease.size
        if whence & 0x10000 != 0 { return total }  // AVSEEK_SIZE
        lock.lock()
        defer { lock.unlock() }
        let target: Int64
        switch whence & ~0x20000 {  // AVSEEK_FORCE
        case SEEK_SET: target = offset
        case SEEK_CUR: target = cursor + offset
        case SEEK_END where total >= 0: target = total + offset
        default: return -1
        }
        guard target >= 0, !stopped else { return -1 }
        cursor = target
        return target
    }

    func cancel() { lease.cancel(for: self) }

    func close() {
        let first = lock.withLock {
            defer { stopped = true }
            return !stopped
        }
        guard first else { return }
        lease.cancel(for: self)
        if ownsLease { lease.retire() }
    }

    func makeIndependentReader() -> IOReader? {
        guard let copy = lease.makeIndependent() else { return nil }
        return SourceReader(lease: copy, ownsLease: true, mayBeDisc: discImageProbeEnabled)
    }

    deinit { if ownsLease { lease.retire() } }
}

/// The same for the folder of a disc.
final class DiscLease: @unchecked Sendable {
    let folder: any DiscFolder
    private let lock = NSLock()
    private var opened: [WeakLease] = []
    private var retired = false
    private var bytesOfClosed: Int64 = 0

    private struct WeakLease { weak var lease: SourceLease? }

    init(_ folder: any DiscFolder) { self.folder = folder }

    func open(_ path: String) -> SourceReader? {
        guard !lock.withLock({ retired }), let source = folder.open(path) else { return nil }
        let lease = SourceLease(source)
        lock.withLock {
            opened.removeAll { $0.lease == nil }
            opened.append(WeakLease(lease: lease))
        }
        return SourceReader(lease: lease, ownsLease: true, mayBeDisc: false)
    }

    var lastError: Int? { lock.withLock { opened }.lazy.compactMap { $0.lease?.lastError }.first }

    func retire() {
        let leases: [WeakLease]? = lock.withLock {
            guard !retired else { return nil }
            retired = true
            return opened
        }
        guard let leases else { return }
        leases.forEach { $0.lease?.retire() }
        folder.close()
    }

    deinit { if !retired { folder.close() } }
}

final class DiscFolderReader: DiscDirectoryReader, @unchecked Sendable {
    private let lease: DiscLease
    let discFiles: [(path: String, size: Int64)]
    let preferredPlaylist: String? = nil

    init(lease: DiscLease) {
        self.lease = lease
        discFiles = lease.folder.files.map { ($0.path, $0.size) }
    }

    func openDiscFile(_ path: String) -> IOReader? { lease.open(path) }
    func read(_ buffer: UnsafeMutablePointer<UInt8>?, size: Int32) -> Int32 { -1 }
    func seek(offset: Int64, whence: Int32) -> Int64 { -1 }
    func close() {}
    func makeIndependentReader() -> IOReader? { DiscFolderReader(lease: lease) }
}

/// What a `MediaSource` is while it is loaded.
@MainActor
final class LoadedSource {
    enum Kind {
        case url(URL)
        case bytes(SourceLease, mayBeDisc: Bool)
        case disc(DiscLease)
    }

    let kind: Kind
    let headers: [String: String]
    let isLive: Bool
    let fileSize: Int64?
    /// Side readers of our own, which end with the film.
    private var side: [Weak] = []

    private struct Weak { weak var lease: SourceLease? }

    init(_ source: MediaSource) {
        func merged(_ headers: [String: String], _ agent: String?) -> [String: String] {
            guard let agent else { return headers }
            return headers.filter { $0.key.lowercased() != "user-agent" }.merging(["User-Agent": agent]) { $1 }
        }
        switch source {
        case .bytes(let bytes, let name):
            let lease = SourceLease(bytes)
            kind = .bytes(lease, mayBeDisc: Self.mayBeDisc(name))
            headers = [:]
            isLive = false
            fileSize = lease.size >= 0 ? lease.size : nil
        case .url(let url, let extra, let agent):
            kind = .url(url)
            headers = merged(extra, agent)
            isLive = false
            fileSize = nil
        case .file(let url) where !Self.mayBeDisc(url.lastPathComponent) && FileManager.default.isReadableFile(atPath: url.path):
            // By its address the engine looks into every file for a disc, and an MP4 may
            // have a disc's mark in the middle of its picture: then it is "damaged".
            let lease = FileByteSource(url: url).map { SourceLease($0) }
            kind = lease.map { .bytes($0, mayBeDisc: false) } ?? .url(url)
            headers = [:]
            isLive = false
            fileSize = lease?.size
        case .file(let url):
            kind = .url(url)
            headers = [:]
            isLive = false
            fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
        case .discFolder(let folder):
            kind = .disc(DiscLease(folder))
            headers = [:]
            isLive = false
            fileSize = nil
        case .live(let url, let extra, let agent):
            kind = .url(url)
            headers = merged(extra, agent)
            isLive = true
            fileSize = nil
        }
    }

    /// A film is not looked at for a disc's signatures, which costs reads.
    static func mayBeDisc(_ name: String) -> Bool {
        let film: Set<String> = ["mkv", "mk3d", "mka", "webm", "mp4", "m4v", "m4a", "mov", "ts", "m2ts", "mts", "avi",
                                 "wmv", "asf", "flv", "mpg", "mpeg", "vob", "rm", "rmvb", "3gp", "ogv", "ogm", "mp3",
                                 "flac", "wav", "aac", "ac3", "eac3", "dts", "thd", "ogg", "opus", "ape", "wv", "aiff"]
        return !film.contains((name as NSString).pathExtension.lowercased())
    }

    /// For the engine; a new one for every load.
    func makeEngineSource() -> AetherEngine::MediaSource {
        switch kind {
        case .url(let url): .url(url)
        case .bytes(let lease, let mayBeDisc): .custom(SourceReader(lease: lease, mayBeDisc: mayBeDisc), formatHint: nil)
        case .disc(let lease): .custom(DiscFolderReader(lease: lease), formatHint: nil)
        }
    }

    /// For a look beside playback; closed by whoever reads it.
    func makeIndependentSource() -> AetherEngine::MediaSource? {
        switch kind {
        case .url(let url): return .url(url)
        case .bytes(let lease, let mayBeDisc):
            guard let copy = lease.makeIndependent() else { return nil }
            side.removeAll { $0.lease == nil }
            side.append(Weak(lease: copy))
            return .custom(SourceReader(lease: copy, ownsLease: true, mayBeDisc: mayBeDisc), formatHint: nil)
        case .disc(let lease): return .custom(DiscFolderReader(lease: lease), formatHint: nil)
        }
    }

    var isURL: Bool { if case .url = kind { true } else { false } }

    var lastError: Int? {
        switch kind {
        case .url: nil
        case .bytes(let lease, _): lease.lastError
        case .disc(let lease): lease.lastError
        }
    }

    var bytesRead: Int64? {
        if case .bytes(let lease, _) = kind { return lease.totalBytesRead }
        return nil
    }

    func retire() {
        side.forEach { $0.lease?.retire() }
        switch kind {
        case .url: break
        case .bytes(let lease, _): lease.retire()
        case .disc(let lease): lease.retire()
        }
    }
}

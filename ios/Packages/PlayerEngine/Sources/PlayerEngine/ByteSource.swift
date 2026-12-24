import Foundation

/// Bytes at positions: how the app hands a file to the player. The app implements
/// it over its Go backend.
///
/// The player reads one source from one thread at a time and never from the main
/// thread. For a second reader (subtitles, stills) it asks `makeIndependent()`.
public protocol ByteSource: AnyObject, Sendable {
    /// Total size in bytes, or a negative value when it is not known.
    var size: Int64 { get }

    /// Reads up to `buffer.count` bytes at `offset` and may block until there are some.
    /// Returns how many were read, 0 at the end, or a negative value on an error. The
    /// value ends up in `PlaybackFailure.sourceCode`.
    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) -> Int

    /// Wakes a blocked `read`, which then returns a negative value. The source stays
    /// usable: the next `read` works as before. Comes from any thread.
    func cancel()

    /// Called once, after the last `read` has returned.
    func close()

    /// A second source over the same bytes, with nothing in common with this one, or
    /// nil if there can't be one (then there are no embedded subtitles ahead of time
    /// and fewer stills). Must return at once: open the connection at the first `read`.
    func makeIndependent() -> (any ByteSource)?
}

/// A folder of a ripped disc (`BDMV`, `VIDEO_TS`), wherever it is.
public protocol DiscFolder: AnyObject, Sendable {
    /// Every file with its path from the folder that holds `BDMV` or `VIDEO_TS`.
    var files: [DiscFile] { get }
    /// Opens one of `files`. Must return at once, like `ByteSource.makeIndependent()`.
    func open(_ path: String) -> (any ByteSource)?
    /// Called once, when nothing of the disc is read any more.
    func close()
}

public struct DiscFile: Sendable, Hashable {
    public var path: String
    public var size: Int64

    public init(path: String, size: Int64) {
        self.path = path
        self.size = size
    }
}

/// A local file as a `ByteSource`.
public final class FileByteSource: ByteSource, @unchecked Sendable {
    private let url: URL
    private let fd: Int32
    public let size: Int64

    public init?(url: URL) {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            Darwin.close(fd)
            return nil
        }
        self.url = url
        self.fd = fd
        self.size = Int64(info.st_size)
    }

    public func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) -> Int {
        while true {
            let n = pread(fd, buffer.baseAddress, buffer.count, off_t(offset))
            if n >= 0 { return n }
            if errno != EINTR { return -Int(errno) }
        }
    }

    public func cancel() {}
    public func close() { Darwin.close(fd) }
    public func makeIndependent() -> (any ByteSource)? { FileByteSource(url: url) }
}

/// A disc folder on this device.
public final class LocalDiscFolder: DiscFolder, @unchecked Sendable {
    private let root: URL
    public let files: [DiscFile]

    public init(url: URL) {
        root = url
        var found: [DiscFile] = []
        let base = url.standardizedFileURL.path
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        if let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) {
            for case let file as URL in all {
                guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                let path = file.standardizedFileURL.path
                guard path.hasPrefix(base) else { continue }
                let relative = path.dropFirst(base.count).drop { $0 == "/" }
                found.append(DiscFile(path: String(relative), size: Int64(values.fileSize ?? 0)))
            }
        }
        files = found.sorted { $0.path < $1.path }
    }

    public func open(_ path: String) -> (any ByteSource)? {
        guard files.contains(where: { $0.path == path }) else { return nil }
        return FileByteSource(url: root.appendingPathComponent(path))
    }

    public func close() {}
}

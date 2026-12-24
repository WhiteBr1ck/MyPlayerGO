import CryptoKit
import Foundation
import Observation
import PlayerEngine
import SwiftUI

/// What files say they are: container, picture, sound and subtitles, read from
/// their first bytes for the page of a film. Kept in the caches folder.
@Observable
final class FileDetails {
    static let shared = FileDetails()

    /// One file; views observe it alone.
    @Observable
    final class Slot {
        fileprivate(set) var details: MediaDetails?
        /// It was looked at and didn't say: the name is all there is.
        fileprivate(set) var isSilent = false
        @ObservationIgnored fileprivate var mark = Mark()
    }

    /// The file as it was when it was read.
    nonisolated struct Mark: Codable, Equatable {
        var size = 0, date = 0
        init() {}
        init(_ i: API.MediaItem) { (size, date) = (i.sizeBytes, i.modTime) }
        /// A list that doesn't know size or date (the history) takes what there is.
        func fits(_ o: Mark) -> Bool { (size == 0 || o.size == 0 || size == o.size) && (date == 0 || o.date == 0 || date == o.date) }
    }

    @ObservationIgnored private var slots: [String: Slot] = [:]
    @ObservationIgnored private var isReading = false
    /// Who reads; tests put an answer of their own there.
    @ObservationIgnored var read: (API.MediaItem) async throws -> MediaDetails = FileDetails.probe

    /// What is known of the file now, from this run or an earlier one.
    func slot(for i: API.MediaItem) -> Slot {
        let key = MetaStore.key(i)
        if let s = slots[key] { return s }
        let s = Slot()
        slots[key] = s
        if let k = Self.kept(key) { (s.details, s.mark) = (k.details, k.mark) }
        return s
    }

    /// Reads the files that aren't known yet, one after the other. Ends with its
    /// task, and at once when a film is opened: that one needs the server more.
    func load(_ files: [API.MediaItem], beside session: PlayerSession) async {
        for i in files where Self.canRead(i) {
            let s = slot(for: i), mark = Mark(i)
            if s.details != nil, s.mark.fits(mark) { continue }
            while s.details == nil || !s.mark.fits(mark) {
                guard await turn(session) else { return }
                isReading = true
                let work = Task { try await read(i) }
                let watch = Task { for await busy in Observations({ session.needsTheServer }) where busy { work.cancel() } }
                let answer = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
                watch.cancel()
                isReading = false
                if Task.isCancelled { return }
                switch answer {
                case .success(let d):
                    s.mark = Mark(i)
                    if s.mark.size == 0 { s.mark.size = Int(d.fileSize ?? 0) }
                    withMotion(.fade) { s.details = d }
                    Self.keep(MetaStore.key(i), d, s.mark)
                case .failure(is CancellationError): continue
                case .failure:
                    withMotion(.fade) { s.isSilent = true }
                }
                break
            }
        }
    }

    /// Waits for the place at the server; false when the page has gone.
    private func turn(_ session: PlayerSession) async -> Bool {
        while isReading || session.needsTheServer {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return false }
        }
        return !Task.isCancelled
    }

    // MARK: Reading

    static func canRead(_ i: API.MediaItem) -> Bool {
        i.isRealFile && i.remoteId.isEmpty && !i.path.isEmpty && !i.isAudio && (i.path as NSString).pathExtension.lowercased() != "strm"
    }

    /// Opened as the player opens it: the copy on the phone first, else the
    /// bytes from Go.
    static func probe(_ i: API.MediaItem) async throws -> MediaDetails {
        let isImage = i.path.lowercased().hasSuffix(".iso")
        var (server, path) = (i.serverId, i.playablePath)
        if let d = Downloads.shared.item(for: i), d.state == "done", FileManager.default.fileExists(atPath: d.localPath) { (server, path) = ("local", d.localPath) }
        if i.hasBlurayMenu, !isImage {
            let files = try await Backend.shared.hostDiscFiles(server, path: path)
            try Task.checkCancellation()
            return try await MediaProbe.details(of: .discFolder(GoDiscFolder(server: server, files: files)))
        }
        guard path.contains("://") else { return try await MediaProbe.details(of: .file(URL(filePath: path))) }
        let source = try await Task.detached(priority: .utility) { [server, path] in try GoByteSource.open(server: server, path: path) }.value
        return try await MediaProbe.details(of: .bytes(source, name: MetaStore.fileName(path)))
    }

    // MARK: Kept

    nonisolated private struct Kept: Codable {
        var version = Self.now
        var mark: Mark
        var value: MediaDetails.Stored
        static let now = 1
        var details: MediaDetails { value.details }
    }

    nonisolated private static let folder: URL = {
        let d = URL.cachesDirectory.appending(path: "library/files", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    nonisolated private static func file(_ key: String) -> URL {
        folder.appending(path: SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".json")
    }

    nonisolated private static func kept(_ key: String) -> Kept? {
        guard let d = try? Data(contentsOf: file(key)), let k = try? JSONDecoder().decode(Kept.self, from: d), k.version == Kept.now else { return nil }
        return k
    }

    nonisolated private static func keep(_ key: String, _ d: MediaDetails, _ mark: Mark) {
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(Kept(mark: mark, value: .init(d))) { try? data.write(to: file(key), options: .atomic) }
        }
    }

    /// Forgets what this run knows; the folder still has it.
    func forget() { slots = [:] }
}

extension PlayerSession {
    /// From the tap until the film plays, and whenever it waits for data.
    var needsTheServer: Bool { isOpening || engine.state.isWaiting }
}

// MARK: - On disk

nonisolated extension MediaDetails {
    /// The package's types in a form that can be written down.
    struct Stored: Codable {
        struct Video: Codable {
            var codec: String, profile: String?, width: Int, height: Int, rate: Double?, depth: Int?, pixels: String?
            var primaries: String?, transfer: String?, matrix: String?, range: String?, dynamic: DynamicRange
            var dolbyProfile: Int?, dolbyBase: Int?, dolbyLayer: String?
        }
        struct Audio: Codable {
            var id: Int, title: String, language: String?, codec: String, channels: Int, layout: String?, rate: Int, depth: Int, bitrate: Int64
            var object: ObjectAudio?, isDefault: Bool, isCommentary: Bool, isDescription: Bool
        }
        struct Subtitle: Codable {
            var id: Int, title: String, language: String?, kind: String, codec: String, isDefault: Bool, isForced: Bool, isForDeaf: Bool
        }
        var container: String?, duration: Double, size: Int64?, bitrate: Int64?
        var video: Video?, audio: [Audio], subtitles: [Subtitle]

        init(_ d: MediaDetails) {
            container = d.container.map { Self.tag($0) }
            (duration, size, bitrate) = (d.duration, d.fileSize, d.bitrate)
            video = d.video.map { v in
                Video(codec: Self.tag(v.codec), profile: v.profile, width: v.width, height: v.height, rate: v.frameRate, depth: v.bitDepth, pixels: v.pixelFormat,
                      primaries: v.primaries, transfer: v.transfer, matrix: v.matrix, range: v.range, dynamic: v.dynamicRange,
                      dolbyProfile: v.dolbyVision?.profile, dolbyBase: v.dolbyVision?.compatibilityID, dolbyLayer: v.dolbyVision?.enhancementLayer?.rawValue)
            }
            audio = d.audio.map { t in
                Audio(id: t.id, title: t.title, language: t.language, codec: Self.tag(t.codec), channels: t.channels, layout: t.layout, rate: t.sampleRate, depth: t.bitDepth,
                      bitrate: t.bitrate, object: t.objectAudio, isDefault: t.isDefault, isCommentary: t.isCommentary, isDescription: t.isVisualImpaired)
            }
            subtitles = d.subtitles.map { t in
                Subtitle(id: t.id, title: t.title, language: t.language, kind: t.kind.rawValue, codec: t.codec, isDefault: t.isDefault, isForced: t.isForced, isForDeaf: t.isHearingImpaired)
            }
        }

        var details: MediaDetails {
            MediaDetails(container: container.map { Self.value($0, Self.containers) ?? .other($0) }, duration: duration, fileSize: size, bitrate: bitrate,
                         video: video.map { v in
                             VideoDetails(codec: Self.value(v.codec, Self.pictures) ?? .other(v.codec), profile: v.profile, width: v.width, height: v.height, frameRate: v.rate, bitDepth: v.depth,
                                          pixelFormat: v.pixels, primaries: v.primaries, transfer: v.transfer, matrix: v.matrix, range: v.range, dynamicRange: v.dynamic,
                                          dolbyVision: v.dolbyProfile.map { .init(profile: $0, compatibilityID: v.dolbyBase, enhancementLayer: v.dolbyLayer.flatMap(DolbyVisionInfo.EnhancementLayer.init)) })
                         },
                         audio: audio.map { t in
                             AudioTrack(id: t.id, title: t.title, language: t.language, codec: Self.value(t.codec, Self.sounds) ?? .other(t.codec), channels: t.channels, layout: t.layout,
                                        sampleRate: t.rate, bitDepth: t.depth, bitrate: t.bitrate, objectAudio: t.object, isDefault: t.isDefault, isCommentary: t.isCommentary, isVisualImpaired: t.isDescription)
                         },
                         subtitles: subtitles.map { t in
                             SubtitleTrack(id: t.id, title: t.title, language: t.language, kind: .init(rawValue: t.kind) ?? .text, codec: t.codec, isDefault: t.isDefault, isForced: t.isForced, isHearingImpaired: t.isForDeaf)
                         })
        }

        private static let containers: [Container] = [.matroska, .webm, .mp4, .mpegTS, .mpegPS, .avi, .flv, .wmv, .hls, .dash, .ogg]
        private static let pictures: [VideoCodec] = [.h264, .hevc, .av1, .vp9, .vp8, .mpeg2, .mpeg4, .vc1]
        private static let sounds: [AudioCodec] = [.aac, .ac3, .eac3, .trueHD, .dts, .dtsHDHighResolution, .dtsHDMasterAudio, .dtsExpress, .flac, .alac, .mp3, .mp2, .opus, .vorbis, .pcm]
        private static func tag(_ c: Container) -> String { if case .other(let s) = c { s } else { "\(c)" } }
        private static func tag(_ c: VideoCodec) -> String { if case .other(let s) = c { s } else { "\(c)" } }
        private static func tag(_ c: AudioCodec) -> String { if case .other(let s) = c { s } else { "\(c)" } }
        private static func value<V>(_ tag: String, _ all: [V]) -> V? { all.first { "\($0)" == tag } }
    }
}

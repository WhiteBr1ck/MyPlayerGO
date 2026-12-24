import CoreGraphics
import Foundation
import SwiftUI
import UIKit

public struct Still: @unchecked Sendable {
    public var image: CGImage
    /// Of the picture, which is a keyframe near the position asked for.
    public var position: Double

    public init(image: CGImage, position: Double) {
        self.image = image
        self.position = position
    }
}

/// Small pictures of any position of the film, from what is buffered if possible, else
/// from the source while playback has enough to go on.
///
/// One at a time: a new request replaces the one that waits. The last ones are kept.
@MainActor @Observable
public final class ThumbnailProvider {
    typealias Loader = @MainActor (_ position: Double, _ width: Int) async -> Still?

    /// There are stills for this film.
    public internal(set) var isAvailable = false

    @ObservationIgnored var loader: Loader?
    /// For films whose stills only the system can draw (Dolby Vision Profile 5).
    public internal(set) var systemView: UIView?

    @ObservationIgnored private let width: Int
    @ObservationIgnored private let capacity: Int
    @ObservationIgnored private var cache: [Int: Still] = [:]
    @ObservationIgnored private var order: [Int] = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var running: Task<Still?, Never>?
    /// Requests that wait for the one that runs. It should then not wait itself.
    @ObservationIgnored private(set) var waiting = 0

    public init(width: Int = 320, capacity: Int = 80) {
        self.width = width
        self.capacity = capacity
    }

    /// nil: there is none (yet), or a later request came.
    public func still(at position: Double) async -> Still? {
        let key = Self.key(position)
        if let hit = cache[key] {
            touch(key)
            return hit
        }
        latest += 1
        let ticket = latest
        let film = generation
        // The one that runs is let finish: stopping it would waste what it has read.
        while let task = running {
            waiting += 1
            _ = await task.value
            waiting -= 1
            if ticket != latest || film != generation || Task.isCancelled { return nil }
        }
        guard let loader else { return nil }
        let width = width
        // It takes itself out, before anybody who waits for it goes on.
        let task = Task { @MainActor [weak self] in
            let still = await loader(position, width)
            if let self, film == self.generation { self.running = nil }
            return still
        }
        running = task
        let still = await task.value
        guard film == generation, let still else { return nil }
        store(still, key: key)
        return still
    }

    /// The nearest one already here, at most `distance` seconds away.
    public func cached(near position: Double, within distance: Double = 30) -> Still? {
        cache.values.filter { abs($0.position - position) <= distance }
            .min { abs($0.position - position) < abs($1.position - position) }
    }

    /// The finger let go: what is being read for a still would keep the film waiting.
    func rest() {
        latest += 1
        running?.cancel()
    }

    func reset() {
        generation += 1
        latest += 1
        cache = [:]
        order = []
        running?.cancel()
        running = nil
        if isAvailable { isAvailable = false }
        if systemView != nil { systemView = nil }
    }

    /// Two seconds share a still.
    private static func key(_ position: Double) -> Int { Int((position / 2).rounded(.down)) }

    private func store(_ still: Still, key: Int) {
        cache[key] = still
        touch(key)
        while order.count > capacity { cache[order.removeFirst()] = nil }
    }

    private func touch(_ key: Int) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}

/// The still of the scrub in progress, whichever way it is drawn. Nothing while there is none.
public struct ScrubStillView: View {
    private let engine: any PlaybackEngine

    public init(engine: any PlaybackEngine) { self.engine = engine }

    public var body: some View {
        if let view = engine.thumbnails.systemView {
            HostedView(view: view)
        } else if let still = engine.scrub?.still {
            Image(decorative: still.image, scale: 1).resizable().scaledToFit()
        }
    }

    private struct HostedView: UIViewRepresentable {
        let view: UIView

        func makeUIView(context: Context) -> UIView { UIView() }

        func updateUIView(_ host: UIView, context: Context) {
            guard view.superview !== host else { return }
            view.frame = host.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(view)
        }
    }
}

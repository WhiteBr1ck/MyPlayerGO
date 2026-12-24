import AetherEngine
import CoreMedia
import Foundation

/// The keyframes the engine has come across so far, by their time in the film.
final class KeyframeIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var times: [Double] = []
    /// How far the engine has read since it last started, and from where.
    private var spanStart = Double.infinity
    private var spanEnd = -Double.infinity
    private var epoch: UInt64 = 0

    func note(_ frame: NativeVideoFrameTime) {
        let time = frame.source.seconds
        guard time.isFinite else { return }
        lock.lock()
        defer { lock.unlock() }
        if frame.epoch != epoch {
            epoch = frame.epoch
            spanStart = .infinity
            spanEnd = -.infinity
        }
        spanStart = min(spanStart, time)
        spanEnd = max(spanEnd, time)
        guard frame.isKeyframe else { return }
        let at = insertion(time)
        if at < times.count, times[at] - time < 0.001 { return }
        if at > 0, time - times[at - 1] < 0.001 { return }
        times.insert(time, at: at)
    }

    func reset() {
        lock.withLock {
            times = []
            spanStart = .infinity
            spanEnd = -.infinity
        }
    }

    /// The first known one after `time`, if everything up to it has been read.
    func next(after time: Double) -> Double? {
        lock.withLock {
            guard spanStart <= time + 0.05 else { return nil }
            let at = insertion(time + 0.05)
            return at < times.count && times[at] <= spanEnd ? times[at] : nil
        }
    }

    /// The last known one before `time`. Reading starts at a keyframe, so everything
    /// between the last start and `time` is known.
    func previous(before time: Double) -> Double? {
        lock.withLock {
            let at = insertion(time - 0.05)
            guard at > 0, times[at - 1] >= spanStart, spanEnd >= time - 0.05 else { return nil }
            return times[at - 1]
        }
    }

    /// The usual distance between two of them.
    var interval: Double? {
        lock.withLock {
            guard times.count > 2 else { return nil }
            let gaps = zip(times.dropFirst(), times).map(-).sorted()
            return gaps[gaps.count / 2]
        }
    }

    private func insertion(_ time: Double) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let mid = (low + high) / 2
            if times[mid] < time { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

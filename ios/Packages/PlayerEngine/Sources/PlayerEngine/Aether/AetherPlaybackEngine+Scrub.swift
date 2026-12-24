import AetherEngine
import Foundation
import UIKit

extension AetherPlaybackEngine {
    // MARK: Scrubbing

    public func beginScrub() {
        guard request != nil, scrub == nil else { return }
        let position = currentPosition
        scrub = ScrubState(position: position, still: thumbnails.cached(near: position, within: 3))
        if engine.scrubPreviewDrawsInView {
            let view = stillView ?? AetherScrubPreviewView()
            stillView = view
            thumbnails.systemView = view
        }
        showStill(at: position)
    }

    public func moveScrub(to position: Double) {
        guard scrub != nil else { return beginScrub() }
        var target = max(0, position)
        if timeline.duration > 0, !timeline.isLive { target = min(target, timeline.duration) }
        scrub?.position = target
        if let near = thumbnails.cached(near: target, within: 3) { scrub?.still = near }
        showStill(at: target)
    }

    public func endScrub(commit: Bool) async {
        guard let target = scrub?.position else { return }
        scrub = nil
        thumbnails.rest()
        stillView?.clear()
        if thumbnails.systemView != nil { thumbnails.systemView = nil }
        if commit { await seek(to: target, mode: .exact) }
        guard scrub == nil else { return }
        await engine.releaseScrubPreviewDecoders()
    }

    private func showStill(at position: Double) {
        if let stillView, thumbnails.systemView != nil {
            Task { _ = await engine.showScrubPreview(atSeconds: position, in: stillView) }
            return
        }
        Task { @MainActor [weak self] in
            guard let self, let still = await self.thumbnails.still(at: position), self.scrub != nil else { return }
            // The finger may be elsewhere by now: the nearer one stays.
            let now = self.scrub?.position ?? position
            if let shown = self.scrub?.still, abs(shown.position - now) < abs(still.position - now) { return }
            self.scrub?.still = still
        }
    }

    /// From the buffer if it is there; else out of the file, where the extractor waits
    /// by itself while playback is short of data.
    func loadStill(at position: Double, width: Int) async -> Still? {
        guard request != nil, wasOpen, !isBroken else { return nil }
        if engine.supportsCacheBackedStills,
           let frame = await engine.scrubPreviewFrame(atSeconds: position, refined: false, maxWidth: width, isCancelled: { Task.isCancelled }),
           abs(frame.actualSeconds - position) <= 12 {
            return Still(image: frame.image, position: frame.actualSeconds)
        }
        guard !timeline.isLive, !Task.isCancelled else { return nil }
        if extractor == nil { extractor = engine.makeFrameExtractor() }
        let mine = ticket
        // It stands back while playback is short of data; that passes.
        for _ in 0..<40 {
            guard let extractor else { return nil }
            switch await extractor.thumbnailOutcome(at: position, maxWidth: width) {
            case .image(let image): return Still(image: image, position: position)
            case .unavailable: return nil
            case .yielded: try? await Task.sleep(for: .milliseconds(200))
            }
            if mine != ticket || thumbnails.waiting > 0 || Task.isCancelled { return nil }
        }
        return nil
    }

    func dropExtractor() {
        guard let old = extractor else { return }
        extractor = nil
        Task { await old.shutdown() }
    }

    // MARK: Keyframes

    @discardableResult
    public func step(to direction: KeyframeDirection) async -> Double? {
        guard request != nil, !isOpening, !isBroken, engine.canSeek else { return nil }
        updateOrigin()
        let from = currentPosition
        let target: Double?
        if engine.videoRoute == .loopback {
            target = await keyframeRead(direction, of: from)
        } else {
            target = await keyframeShown(direction, of: from)
        }
        guard let target else {
            // Looking for it has moved the film.
            if abs(currentPosition - from) > 0.1 { await seek(to: from, mode: .exact) }
            return nil
        }
        return await seek(to: target, mode: .exact) ? target : nil
    }

    /// Out of what the engine has packed for AVPlayer so far.
    private func keyframeRead(_ direction: KeyframeDirection, of from: Double) async -> Double? {
        let mine = ticket
        func known() -> Double? {
            switch direction {
            case .next: keyframes.next(after: from + origin).map { $0 - origin }
            case .previous: keyframes.previous(before: from + origin).map { $0 - origin }
            }
        }
        if let time = known() { return time }
        // Not read yet. Forwards it only has to go on; backwards it has to start
        // earlier, which it does at a keyframe.
        guard direction == .previous else { return await wait(for: known) }
        var back = max(keyframes.interval ?? 0, 2) * 1.5
        while from > 0.05 {
            await seek(to: max(0, from - back), mode: .exact)
            guard mine == ticket else { return nil }
            if let time = await wait(for: known) { return time }
            guard from - back > 0, back < 60 else { return nil }
            back *= 2
        }
        return nil
    }

    /// Decoded here, the engine doesn't say where the keyframes are. But a still that isn't
    /// refined is one, and carries its time.
    private func keyframeShown(_ direction: KeyframeDirection, of from: Double) async -> Double? {
        let mine = ticket
        /// `patient`: it is being read now, so it will be there in a moment.
        func keyframe(before time: Double, patient: Bool = false) async -> Double? {
            let begun = ContinuousClock.now
            while mine == ticket, time > 0 {
                let asked = ContinuousClock.now
                if let still = await engine.scrubPreviewFrame(atSeconds: time, refined: false, maxWidth: 64,
                                                              isCancelled: { false }) { return still.actualSeconds }
                // Gone at once: not buffered. After a while: the decoder was only being
                // opened, for which the engine doesn't wait long enough.
                let slow = ContinuousClock.now - asked > .milliseconds(200)
                guard slow || patient, ContinuousClock.now - begun < .seconds(3) else { return nil }
                try? await Task.sleep(for: .milliseconds(30))
            }
            return nil
        }
        switch direction {
        case .previous:
            if let time = await keyframe(before: from - 0.05), time < from - 0.05 { return time }
            // Not kept any more: from further back it is read again.
            guard from > 0.05, mine == ticket else { return nil }
            await seek(to: max(0, from - 3), mode: .exact)
            if let time = await keyframe(before: from - 0.05, patient: true), time < from - 0.05 { return time }
            return nil
        case .next:
            var found: Double?
            for ahead in 1...30 {
                let time = from + Double(ahead)
                guard timeline.duration <= 0 || time < timeline.duration, mine == ticket else { break }
                if let key = await keyframe(before: time), key > from + 0.05 { found = key; break }
            }
            // There may be one in between.
            while let time = found, let earlier = await keyframe(before: time - 0.05), earlier > from + 0.05, earlier < time - 0.05 {
                found = earlier
            }
            return found
        }
    }

    private func wait(for known: () -> Double?) async -> Double? {
        for _ in 0..<40 {
            if let time = known() { return time }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return known()
    }
}

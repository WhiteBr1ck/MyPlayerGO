#if DEBUG
import PlayerEngine
import SwiftUI

/// The player over a film that isn't there (`FakePlaybackEngine`), to look at
/// every state, or over a real one of the test lab (`-player-file
/// 测试/HDR/x.mkv`, `-player-server WebDAV`, `-player-queue` with its folder): `-player-demo [film|error|buffering]`, `-player-glass`,
/// `-player-card speed`, `-player-paused`, `-player-at 1500`,
/// `-player-landscape`, `-player-script hide,1,show,1,card:audio,1,close`
/// (numbers are seconds to wait), `-player-danmaku 5000` comments in ten
/// minutes, `-player-meter` prints how the main thread and the frames do.
struct PlayerDemo: View {
    static var isAsked: Bool { arguments.contains("-player-demo") }
    static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static func value(_ name: String) -> String? {
        guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count, !arguments[i + 1].hasPrefix("-") else { return nil }
        return arguments[i + 1]
    }

    @State private var session: PlayerSession?

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            if let session {
                VStack {
                    Button("Player") { session.isPresented = true }.frame(maxHeight: .infinity)
                    HStack { RoundedRectangle(cornerRadius: 7).fill(.sunken).frame(width: 34, height: 34).playerMiniArtwork(); Spacer() }.padding(.horizontal, 32).padding(.bottom, 60)
                }
                .playerCover().environment(session).environment(Router.shared)
            }
        }
        .environment(AppModel.shared)
        .task { await start() }
    }

    private func start() async {
        guard session == nil else { return }
        Launch().start()
        try? await AppModel.shared.load()
        UserDefaults.standard.removeObject(forKey: "playerStatistics")
        if Self.arguments.contains("-player-zh") { Language.shared.code = .chinese }
        Preferences.shared.controlStyle = Self.arguments.contains("-player-glass") ? .glass : .flat
        if Self.value("-player-channel") != nil || Self.value("-player-path") != nil { await playOther(); await dress(); return }
        if let file = Self.value("-player-file") { await playLab(file); await dress(); return }
        let kind = Self.value("-player-demo") ?? "film"
        let engine = FakePlaybackEngine()
        let s = PlayerSession(engine: engine)
        session = s
        s.isPresented = true
        var r = PlaybackRequest(source: .file(URL(filePath: "/dev/null")), title: "The Harbour", startPosition: Self.value("-player-at").flatMap(Double.init) ?? 1500)
        r.subtitle = .track(5)
        if kind == "error" { engine.script.failure = PlaybackFailure(.sourceUnreachable) }
        try? await engine.load(r)
        if Self.arguments.contains("-player-paused") { engine.pause() }
        if kind == "buffering" { engine.setBuffering(.some(0.42)) }
        try? await Task.sleep(for: .seconds(1))
        await dress()
    }

    /// What the arguments ask for on top.
    private func dress() async {
        guard let s = session else { return }
        if let n = Self.value("-player-danmaku").flatMap(Int.init) { PlayerUI.of(s).demoComments = Self.comments(n, from: s.engine.currentPosition) }
        if Self.arguments.contains("-player-meter") { FrameMeter.shared.start() }
        if Self.arguments.contains("-player-landscape") { try? await Task.sleep(for: .seconds(1)); if !PlayerUI.of(s).metrics.isLandscape { PlayerUI.of(s).rotate(); try? await Task.sleep(for: .seconds(1)) } }
        if let c = Self.value("-player-card").flatMap(PlayerCardKind.init) { PlayerUI.of(s).open(c) }
        for step in (Self.value("-player-script") ?? "").split(separator: ",") { await run(String(step), PlayerUI.of(s)) }
    }

    private static func comments(_ n: Int, from: Double) -> [API.Comment] {
        let words = ["前方高能", "哈哈哈哈哈", "这个镜头太美了", "名场面打卡", "配乐绝了", "泪目", "第三次看了，还是会哭", "导演你出来，我保证不打你", "2333", "awsl", "这里的伏笔要到最后才懂", "Beautiful shot"]
        let colors = [0xffffff, 0xffffff, 0xffffff, 0xffffff, 0xff5555, 0x55c8ff, 0xffe066, 0x111111]
        return (0..<n).map { i in
            var c = API.Comment()
            c.t = max(0, from - 10) + Double(i) * 600 / Double(n)
            c.m = i % 17 == 0 ? 5 : i % 23 == 0 ? 4 : 1
            c.c = colors[(i * 7) % colors.count]
            c.s = words[(i * 5) % words.count] + (i % 3 == 0 ? "" : " \(i)")
            return c
        }
    }

    /// Moves about and opens cards at random for so many seconds; how it goes
    /// is written to Documents/soak.txt, a line every 10 s.
    private func soak(_ seconds: Double, _ ui: PlayerUI) async {
        let file = URL.documentsDirectory.appending(path: "soak.txt"), start = Date.now, e = ui.engine
        var lines: [String] = [], noted = Date.distantPast, stuck = 0, last = -1.0, moves = 0
        while Date.now.timeIntervalSince(start) < seconds {
            let kinds: [PlayerCardKind] = [.speed, .audio, .subtitles, .danmaku, .chapters]
            switch Int.random(in: 0..<10) {
            case 0..<4: ui.jump(to: .random(in: 0...max(1, e.timeline.duration - 30))); moves += 1
            case 4: ui.skip(.forward)
            case 5: ui.skip(.back)
            case 6: ui.beginScrub(); for i in 1...20 { ui.moveScrub(to: Double(i) / 20 * e.timeline.duration * .random(in: 0.2...0.9)); try? await Task.sleep(for: .milliseconds(30)) }; ui.endScrub(); moves += 1
            case 7: ui.toggleAspect()
            default: ui.open(kinds.randomElement()!); try? await Task.sleep(for: .seconds(1.5)); ui.closeCard()
            }
            try? await Task.sleep(for: .seconds(3))
            // The clock has to go on.
            if e.currentPosition == last { stuck += 1 }
            last = e.currentPosition
            if Date.now.timeIntervalSince(noted) > 10 {
                noted = .now
                lines.append(String(format: "%4.0f s  %4d MB  at %5.0f  moves %d  stood still %d  \(e.state)", Date.now.timeIntervalSince(start), e.statistics?.memoryMB ?? 0, e.currentPosition, moves, stuck))
                try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            }
        }
        lines.append("done"); try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func run(_ step: String, _ ui: PlayerUI) async {
        let part = step.split(separator: ":").map(String.init)
        switch part[0] {
        case "hide": ui.hideControls()
        case "show": ui.showControls()
        case "card": if part.count > 1, let c = PlayerCardKind(rawValue: part[1]) { ui.open(c) }
        case "close": ui.closeCard()
        case "back": ui.skip(.back)
        case "forward": ui.skip(.forward, at: part.count > 1 ? CGPoint(x: ui.metrics.size.width * 0.8, y: ui.metrics.size.height / 2) : nil)
        case "rate": ui.setRate(Double(part.last ?? "") ?? 1)
        case "hold": ui.beginHold()
        case "release": ui.endHold()
        case "lock": ui.lock()
        case "sub": ui.engine.selectSubtitleTrack(part.count > 1 ? Int(part[1]) : nil)
        case "second": ui.engine.selectSubtitleTrack(part.count > 1 ? Int(part[1]) : nil, for: .secondary)
        case "tracks": print("DEMO", ui.engine.subtitleTracks.map { "\($0.id) \($0.kind) \($0.title)" })
        case "own": AppModel.shared.subtitleStyle.assOverrideScope = part.count > 1 ? part[1] : "force-all"
        case "place": AppModel.shared.subtitleStyle.secondaryPos = part.count > 1 ? part[1] : "top"
        case "danmaku": do { try await Backend.shared.danmakuSetServer("http://127.0.0.1:18900/token-lab") } catch { print("DEMO", error) }
        case "auto": AppModel.shared.settings.skipAutoIntro = part.last != "off"; await AppModel.shared.saveNow()
        case "speed": AppModel.shared.settings.showNetSpeed = true
        case "online": ui.show(.onlineSubtitles)
        case "translate":
            do { _ = try await Backend.shared.subTransOptions("en", both: true); _ = try await Backend.shared.subTransStart() } catch { print("DEMO", error) }
            for _ in 0..<16 { try? await Task.sleep(for: .milliseconds(500)); if let t = try? await Backend.shared.subTransGet() { print("DEMO", t.phase, t.done, t.total, t.error, t.ready) } }
        case "stats": withMotion(.fade) { ui.showsStatistics = true }
        case "info": ui.show(.information)
        case "to": if let t = Double(part.count > 1 ? part[1] : "") { ui.jump(to: t < 0 ? ui.engine.timeline.duration + t : t) }
        case "rotate": ui.rotate()
        case "fill": ui.toggleAspect()
        case "minimize": ui.minimize()
        case "present": ui.session.isPresented = true
        case "soak": await soak(Double(part.count > 1 ? part[1] : "") ?? 60, ui)
        case "next": ui.session.playNext()
        case "previous": ui.session.playPrevious()
        case "play": ui.engine.play()
        case "pause": ui.engine.pause()
        case "scrub":
            ui.beginScrub()
            let from = ui.engine.currentPosition, to = Double(part.count > 1 ? part[1] : "") ?? from + 600
            for i in 1...40 { ui.moveScrub(to: from + (to - from) * Double(i) / 40); try? await Task.sleep(for: .milliseconds(30)) }
        case "drop": ui.endScrub()
        case let n: if let d = Double(n) { try? await Task.sleep(for: .seconds(d)) }
        }
    }

    /// A channel of the lab by its number, or files of this Mac (music).
    private func playOther() async {
        guard let engine = try? AetherPlaybackEngine() else { return }
        let s = PlayerSession(engine: engine)
        session = s
        engine.volume = 0
        if let n = Self.value("-player-channel").flatMap(Int.init) {
            var all = (try? await Backend.shared.iptvGetData())?.channels ?? []
            if all.isEmpty {
                var source = API.Source()
                source.name = "Lab"; source.url = "http://127.0.0.1:18800/playlist.m3u"
                do { _ = try await Backend.shared.iptvSaveSource(source) } catch { print("DEMO", error) }
                for _ in 0..<40 where all.isEmpty { try? await Task.sleep(for: .milliseconds(250)); all = (try? await Backend.shared.iptvGetData())?.channels ?? [] }
            }
            guard let c = all.first(where: { $0.number == n }) else { print("DEMO no channel", all.map(\.number)); return }
            // The backend knows of the player only once a file was played.
            var first = API.PlayRequest()
            first.path = "/dev/null.mp4"; first.serverId = "local"
            try? await Backend.shared.hostPlay(first)
            s.playChannel(c.asChannel, group: "")
        } else if let path = Self.value("-player-path") {
            let folder = (path as NSString).deletingLastPathComponent
            let list = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted().map { name in
                var i = API.MediaItem()
                i.path = folder + "/" + name; i.id = "file:" + i.path; i.title = (name as NSString).deletingPathExtension; i.serverId = "local"; i.isRealFile = true
                return i
            }
            if let i = list.first(where: { $0.path == path }) { s.play(i, in: list, fromStart: true, at: Self.value("-player-at").flatMap(Double.init)) }
        }
        for _ in 0..<60 where engine.state != .playing { try? await Task.sleep(for: .milliseconds(200)) }
    }

    /// A film of a server of ios/testlab, all of them on this Mac's loopback.
    private func playLab(_ file: String) async {
        guard let engine = try? AetherPlaybackEngine() else { return }
        let s = PlayerSession(engine: engine)
        session = s
        engine.volume = 0
        var server = API.MountServer()
        let proto = Self.value("-player-server") ?? "WebDAV"
        server.id = "lab-\(proto.lowercased())"; server.name = "Lab \(proto)"; server.protocol = proto
        server.host = "127.0.0.1"; server.username = "test"; server.password = "test123"
        switch proto {
        case "SMB": server.port = 18445; server.path = "/media"
        case "NFS": server.port = 12049; server.mountPort = 12049; server.path = "/media"
        default: server.port = 18080; server.path = "/dav"; server.scheme = "http"
        }
        do {
            let known = try await Backend.shared.upsertServer(server)
            var path = "/", parts = file.split(separator: "/").map(String.init)
            let name = parts.removeLast()
            for p in parts { path = try await Backend.shared.listDirectory(known.id, path: path).entries.first { $0.name == p }?.path ?? path }
            let entries = try await Backend.shared.listDirectory(known.id, path: path).entries
            guard let item = entries.first(where: { $0.name == name })?.media else { Toast.error("no \(name)"); return }
            let all = entries.compactMap(\.media)
            s.play(item, in: Self.arguments.contains("-player-queue") ? all : [], fromStart: true, at: Self.value("-player-at").flatMap(Double.init))
        } catch { print("DEMO", error); Toast.error(error.localizedDescription) }
        for _ in 0..<100 where engine.state != .playing { try? await Task.sleep(for: .milliseconds(200)) }
        if Self.arguments.contains("-player-paused") { engine.pause() }
    }
}
/// Counts the frames of the main thread and the gaps between them.
final class FrameMeter: NSObject {
    static let shared = FrameMeter()
    private var link: CADisplayLink?
    private var last = 0.0, since = 0.0, frames = 0, worst = 0.0, late = 0, busy = 0.0

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    /// Also into Documents/meter.txt: a test has no console.
    private let file: FileHandle? = {
        let u = URL.documentsDirectory.appending(path: "meter.txt")
        try? Data().write(to: u)
        return try? FileHandle(forWritingTo: u)
    }()
    func say(_ line: String) { print(line); try? file?.write(contentsOf: Data((line + "\n").utf8)) }

    /// Moves the page on the screen down and up by itself: a test that swipes
    /// also reads the whole screen, which stops the app longer than anything here.
    func roll(to stop: Double? = nil) async {
        func all(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let page = all(w).filter({ $0.window != nil && !$0.isHidden && $0.contentSize.height > $0.bounds.height + 200 && $0.bounds.width > w.bounds.width * 0.8 }).max(by: { $0.bounds.height < $1.bounds.height }) else { say("no page to roll"); return }
        if let stop { page.setContentOffset(CGPoint(x: 0, y: min(stop, page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom)), animated: true); return }
        for round in 1...4 {
            for down in [true, false] {
                say("ROLL \(round) \(down ? "down" : "up") of \(Int(page.contentSize.height))")
                let top = -page.adjustedContentInset.top, end = page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
                var y = down ? top : end, before = CACurrentMediaTime()
                while down ? y < end : y > top {
                    try? await Task.sleep(for: .milliseconds(4))
                    let now = CACurrentMediaTime()
                    y += (down ? 1 : -1) * 1400 * (now - before); before = now
                    at = y
                    page.contentOffset.y = min(max(y, top), end)
                }
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
        say("ROLLED")
    }
    private var at = 0.0

    private static func mainThreadTime() -> Double {
        var t = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
        return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if since == 0 { since = now; last = now; busy = Self.mainThreadTime(); return }
        let gap = now - last
        last = now; frames += 1; worst = max(worst, gap)
        if gap > l.duration * 1.8 { late += 1 }
        if gap > 0.03 { say(String(format: "LATE %.0f ms at %.2f, page at %.0f", gap * 1000, now, at)) }
        guard now - since >= 5 else { return }
        let cpu = Self.mainThreadTime() - busy
        say(String(format: "METER %.1f fps, worst gap %.1f ms, %d late, main thread %.1f %%", Double(frames) / (now - since), worst * 1000, late, cpu / (now - since) * 100))
        since = now; frames = 0; worst = 0; late = 0; busy = Self.mainThreadTime()
    }
}
#endif

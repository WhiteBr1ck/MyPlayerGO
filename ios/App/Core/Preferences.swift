import Foundation
import Observation
import PlayerEngine

/// Preferences of this device that the backend's settings have no field
/// for. Kept in UserDefaults.
@Observable
final class Preferences {
    static let shared = Preferences()

    enum HomeStyle: String, CaseIterable, Codable { case library, media, welcome }
    enum ControlStyle: String, CaseIterable, Codable { case flat, glass }
    /// What a film does when the full-screen player is put away.
    enum Minimizing: String, CaseIterable, Codable { case pause, play, close }

    /// 杜比视界 P7 FEL.
    var felHandling: FELHandling { didSet { store(felHandling.rawValue, "felHandling") } }
    /// 播放器控制栏: 扁平模糊 / 液态玻璃.
    var controlStyle: ControlStyle { didSet { store(controlStyle.rawValue, "controlStyle") } }
    var playsInBackground: Bool { didSet { store(playsInBackground, "playsInBackground") } }
    /// 首页样式. Of this device: a phone's home needn't be the desk's.
    var homeStyle: HomeStyle { didSet { store(homeStyle.rawValue, "homeStyle") } }
    /// 4K, Dolby Vision, Atmos … under the files of a folder.
    var showsFormats: Bool { didSet { store(showsFormats, "showsFormats") } }
    /// The tab bar makes itself small while one scrolls down.
    var tabBarMinimizes: Bool { didSet { store(tabBarMinimizes, "tabBarMinimizes") } }
    var minimizing: Minimizing { didSet { store(minimizing.rawValue, "minimizing") } }
    var startsPiPOnLeaving: Bool { didSet { store(startsPiPOnLeaving, "startsPiPOnLeaving") } }

    /// 手势: all of them, and what each one does.
    var gestures: Bool { didSet { store(gestures, "gestures") } }
    var gesture: Gestures { didSet { if let d = try? JSONEncoder().encode(gesture) { store(d, "gesture") } } }
    /// At the end of the player's line: how long the film is, not what is left.
    var showsTotalTime: Bool { didSet { store(showsTotalTime, "showsTotalTime") } }
    /// The speed while a finger is held on the picture.
    /// As fast as a film goes with every picture shown.
    static let fastest = 2.0
    var holdSpeed: Double { didSet { store(holdSpeed, "holdSpeed") } }
    /// How much of the films watched is kept, in MB; 0 nothing. `Launch` reads it too.
    var diskCacheMb: Int { didSet { store(diskCacheMb, "diskCacheMb") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let fel = defaults.string(forKey: "felHandling").flatMap(FELHandling.init) ?? .curveFold
        felHandling = FELHandling.available.contains(fel) ? fel : .curveFold
        controlStyle = defaults.string(forKey: "controlStyle").flatMap(ControlStyle.init) ?? .flat
        playsInBackground = defaults.object(forKey: "playsInBackground") as? Bool ?? false
        homeStyle = defaults.string(forKey: "homeStyle").flatMap(HomeStyle.init) ?? .library
        showsFormats = defaults.bool(forKey: "showsFormats")
        tabBarMinimizes = defaults.object(forKey: "tabBarMinimizes") as? Bool ?? true
        minimizing = defaults.string(forKey: "minimizing").flatMap(Minimizing.init) ?? .pause
        startsPiPOnLeaving = defaults.bool(forKey: "startsPiPOnLeaving")
        gestures = defaults.object(forKey: "gestures") as? Bool ?? true
        gesture = defaults.data(forKey: "gesture").flatMap { try? JSONDecoder().decode(Gestures.self, from: $0) } ?? Gestures()
        showsTotalTime = defaults.bool(forKey: "showsTotalTime")
        holdSpeed = min(defaults.object(forKey: "holdSpeed") as? Double ?? Self.fastest, Self.fastest)
        diskCacheMb = defaults.object(forKey: "diskCacheMb") as? Int ?? 2048
    }

    /// As on the first launch (恢复全部默认设置).
    func reset() {
        felHandling = .curveFold
        controlStyle = .flat
        playsInBackground = false
        homeStyle = .library
        showsFormats = false
        tabBarMinimizes = true
        minimizing = .pause
        startsPiPOnLeaving = false
        gestures = true
        gesture = Gestures()
        showsTotalTime = false
        holdSpeed = Self.fastest
        diskCacheMb = 2048
        defaults.removeObject(forKey: "danmakuDensity")
    }

    private func store(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }
}

/// What the fingers do on the picture.
nonisolated struct Gestures: Codable, Hashable, Sendable {
    enum Zone: String, CaseIterable, Codable, Sendable { case left, middle, right }
    enum Slide: String, CaseIterable, Codable, Sendable { case brightness, volume, none }
    enum Tap: String, CaseIterable, Codable, Sendable { case pause, back, forward, none }

    /// Up and down at the sides.
    var leftSlide = Slide.brightness, rightSlide = Slide.volume
    /// Two quick taps.
    var leftTap = Tap.pause, middleTap = Tap.pause, rightTap = Tap.pause
    /// How wide each side is, as a share of the screen.
    var side = 0.33
    /// How far up and down goes with the same way of the finger.
    var slideSpeed = 1.0
    /// Sideways moves in time.
    var seeks = true
    /// Seconds from edge to edge; 0: by the film's length, -1: the whole film.
    var seekSpan = 0
    var holds = true
    /// Down in the middle puts the player away.
    var pulls = true
    var twoFingers = true
    var pinches = true

    func zone(_ x: Double) -> Zone { x < side ? .left : x > 1 - side ? .right : .middle }
    func tap(_ z: Zone) -> Tap { switch z { case .left: leftTap; case .middle: middleTap; case .right: rightTap } }

    /// Seconds from edge to edge of a film this long.
    func span(of duration: Double) -> Double {
        switch seekSpan {
        case -1: max(1, duration)
        case 0: min(240, max(90, duration / 25))
        default: Double(seekSpan)
        }
    }
}

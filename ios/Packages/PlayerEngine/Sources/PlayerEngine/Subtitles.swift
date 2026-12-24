import CoreGraphics
import Foundation

public struct SubtitleColor: Sendable, Equatable, Hashable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// A piece of text in one style. What is nil or false is the reader's own choice.
public struct SubtitleRun: Sendable, Equatable {
    public var text: String
    public var color: SubtitleColor?
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderlined: Bool
    public var isStruckThrough: Bool
    public var fontName: String?
    /// In the script's own points (a picture 288 high unless it says otherwise): a hint, not a size.
    public var fontSize: Double?

    public init(_ text: String, color: SubtitleColor? = nil, isBold: Bool = false, isItalic: Bool = false,
                isUnderlined: Bool = false, isStruckThrough: Bool = false, fontName: String? = nil,
                fontSize: Double? = nil) {
        self.text = text
        self.color = color
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderlined = isUnderlined
        self.isStruckThrough = isStruckThrough
        self.fontName = fontName
        self.fontSize = fontSize
    }
}

public struct SubtitleText: Sendable, Equatable {
    public var runs: [SubtitleRun]
    /// As on a number pad: 1 bottom left, 2 bottom, 9 top right. nil: where the reader wants it.
    public var alignment: Int?
    /// Where that corner goes, 0...1 of the picture from the top left.
    public var anchor: CGPoint?

    public var plain: String { runs.map(\.text).joined() }

    public init(runs: [SubtitleRun], alignment: Int? = nil, anchor: CGPoint? = nil) {
        self.runs = runs
        self.alignment = alignment
        self.anchor = anchor
    }
}

public struct SubtitlePicture: @unchecked Sendable, Equatable {
    public var image: CGImage
    /// Where it goes, 0...1 of `canvas`.
    public var frame: CGRect
    /// The size of the area the disc drew on, or zero for that of the video. It is laid
    /// over the video with the same width and the same centre: a film cut to 2.39:1
    /// keeps its subtitles where they were, also below the picture.
    public var canvas: CGSize
    public var isForced: Bool

    public init(image: CGImage, frame: CGRect, canvas: CGSize = .zero, isForced: Bool = false) {
        self.image = image
        self.frame = frame
        self.canvas = canvas
        self.isForced = isForced
    }

    /// Where the picture goes in a view that shows the video at `videoRect`.
    /// `videoSize` is the video's coded size.
    public func rect(in videoRect: CGRect, videoSize: CGSize) -> CGRect {
        var canvasRect = videoRect
        if canvas.width > 0, canvas.height > 0, videoSize.width > 0, videoSize.height > 0 {
            let height = canvas.height * videoSize.width / canvas.width * videoRect.height / videoSize.height
            canvasRect = CGRect(x: videoRect.minX, y: videoRect.midY - height / 2, width: videoRect.width, height: height)
        }
        return CGRect(x: canvasRect.minX + frame.minX * canvasRect.width,
                      y: canvasRect.minY + frame.minY * canvasRect.height,
                      width: frame.width * canvasRect.width,
                      height: frame.height * canvasRect.height)
    }

    public static func == (a: SubtitlePicture, b: SubtitlePicture) -> Bool {
        a.image === b.image && a.frame == b.frame && a.canvas == b.canvas && a.isForced == b.isForced
    }
}

/// An event of an ASS script as Matroska stores it:
/// `ReadOrder,Layer,Style,Name,MarginL,MarginR,MarginV,Effect,Text`, which is what
/// `ass_process_chunk` takes together with the cue's start and length.
public struct ASSEvent: Sendable, Equatable {
    public var raw: String

    public init(raw: String) { self.raw = raw }

    /// The text without its tags, for where there is no renderer. Empty for a drawing.
    public var plain: String {
        let fields = raw.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
        guard fields.count == 9 else { return "" }
        var out = ""
        var tag = ""
        var inTag = false
        var drawing = false
        for c in fields[8] {
            if inTag {
                if c == "}" {
                    inTag = false
                    if let p = tag.range(of: #"\\p\s*[0-9]"#, options: .regularExpression) {
                        drawing = tag[p].last != "0"
                    }
                } else { tag.append(c) }
            } else if c == "{" {
                inTag = true
                tag = ""
            } else if !drawing { out.append(c) }
        }
        return out.replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\h", with: " ")
    }
}

public enum SubtitleContent: Sendable, Equatable {
    case text(SubtitleText)
    case picture(SubtitlePicture)
    /// Only with `PlaybackRequest.keepsASSMarkup`.
    case ass(ASSEvent)
}

public struct SubtitleCue: Identifiable, Sendable, Equatable {
    public var id: Int
    /// On the axis of `timeline.position`, without the delay the user set.
    public var start: Double
    public var end: Double
    public var content: SubtitleContent

    public init(id: Int, start: Double, end: Double, content: SubtitleContent) {
        self.id = id
        self.start = start
        self.end = end
        self.content = content
    }

    public var plainText: String? {
        switch content {
        case .text(let text): text.plain
        case .ass(let event): event.plain
        case .picture: nil
        }
    }
}

/// A font that came with the file.
public struct AttachedFont: Sendable, Equatable {
    public var name: String
    public var data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

/// The subtitles of one track as they come: one of these for the main track and one
/// for the second.
@MainActor @Observable
public final class SubtitleFeed {
    /// What belongs on the screen now, the delay counted in. Changes only when a line
    /// comes or goes.
    public internal(set) var visible: [SubtitleCue] = []
    /// Everything known around the position, by start time: up to 5 minutes back and a
    /// minute ahead. For a renderer of its own, or a list of lines.
    public internal(set) var cues: [SubtitleCue] = []
    /// The styles of an ASS track (`[Script Info]` and `[V4+ Styles]`).
    public internal(set) var assHeader: String?
    public internal(set) var isLoading = false

    /// The track whose file is being read again: until its lines come the old ones
    /// stay, and it counts as selected.
    @ObservationIgnored var held: Int?

    public init() {}

    func reset() {
        held = nil
        if !visible.isEmpty { visible = [] }
        if !cues.isEmpty { cues = [] }
        if assHeader != nil { assHeader = nil }
        if isLoading { isLoading = false }
    }

    /// `time`: the position with the delay taken off.
    func show(at time: Double) {
        // A clock that stops at the start of a line can read a hair less.
        let now = SubtitleFeed.cues(cues, at: time + 0.005)
        if now != visible { visible = now }
    }

    nonisolated static func cues(_ cues: [SubtitleCue], at time: Double) -> [SubtitleCue] {
        // Sorted by start: everything after the first one still to come is out.
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return cues[..<low].filter { $0.end > time }
    }
}

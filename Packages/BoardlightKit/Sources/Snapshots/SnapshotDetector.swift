import Foundation

/// A small grey copy of one video frame.
public struct GrayFrame: Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

/// A moment the pen or mouse button was held down.
public struct Stroke: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

/// Picks the moments where the board is worth keeping (SPEC 4.3). Feed it one frame per tick.
///
/// A snapshot is taken when something new has appeared since the last one, the picture has held
/// still for `quiet` seconds and no stroke was drawn in that time. A board that is wiped or
/// switched before it ever rested is kept too.
public struct SnapshotDetector {
    public static let tick = 0.5
    public static let quiet = 3.0

    /// A pixel changed if its brightness moved by more than this (0...255).
    static let pixelThreshold = 28
    /// Over the quiet period, less than this share changing means "held still" (a moving cursor is about 0.1%).
    static let stillShare = 0.002
    /// This much of the picture differing from the last snapshot means something new was written.
    static let newShare = 0.003
    /// This much changing in one tick means the board was wiped or switched.
    static let switchShare = 0.25
    /// Two snapshots differing by less than this show the same board.
    static let duplicateShare = 0.005

    public struct Pick: Equatable, Sendable {
        /// The time the frame shows.
        public var time: TimeInterval
        public var frameIndex: Int
    }

    private let strokes: [Stroke]
    /// Pixels to leave out: parts of the screen that never stop moving, such as a webcam.
    private let ignored: [Bool]?

    private var history: [GrayFrame] = []
    private var reference: GrayFrame?
    private var kept: [(pick: Pick, frame: GrayFrame)] = []
    private var index = -1
    private var nextStroke = 0

    /// How many boards are kept so far.
    var count: Int { kept.count }
    /// The boards kept after the first `start`, including one that replaced its predecessor.
    func picks(from start: Int) -> [Pick] {
        kept.dropFirst(max(0, start - 1)).map(\.pick)
    }

    public init(strokes: [Stroke] = [], ignored: [Bool]? = nil) {
        self.strokes = strokes.sorted { $0.start < $1.start }
        self.ignored = ignored
    }

    /// `frame` is what the screen showed at `index * tick`.
    public mutating func add(_ full: GrayFrame) {
        let frame = Self.blanked(full, ignored)
        index += 1
        let time = Double(index) * Self.tick
        if reference == nil { reference = frame }

        if let previous = history.last, share(previous, frame) > Self.switchShare,
           let reference, share(reference, previous) >= Self.newShare, Self.hasContent(previous) {
            keep(previous, index: index - 1)
        }

        history.append(frame)
        let span = Int(Self.quiet / Self.tick)
        if history.count > span + 1 { history.removeFirst() }
        guard history.count == span + 1, let reference else { return }

        if history.dropLast().allSatisfy({ share($0, frame) < Self.stillShare }),
           !strokeActive(from: time - Self.quiet, to: time),
           share(reference, frame) >= Self.newShare {
            if Self.hasContent(frame) {
                keep(frame, index: index)
            } else {
                // A wiped board: nothing to keep, but new writing is measured from here.
                self.reference = frame
            }
        }
    }

    /// Call after the last frame.
    public mutating func finish() -> [Pick] {
        if let last = history.last, let reference, share(reference, last) >= Self.newShare, Self.hasContent(last) {
            keep(last, index: index)
        }
        return kept.map(\.pick)
    }

    private mutating func keep(_ frame: GrayFrame, index: Int) {
        reference = frame
        let pick = Pick(time: Double(index) * Self.tick, frameIndex: index)
        // The same board a little further on replaces the one before it. It may also have caught
        // up with a board kept earlier, so that is checked either way.
        if let last = kept.last, share(last.frame, frame) < Self.duplicateShare { kept.removeLast() }
        if !kept.contains(where: { share($0.frame, frame) < Self.duplicateShare }) { kept.append((pick, frame)) }
    }

    private mutating func strokeActive(from: TimeInterval, to: TimeInterval) -> Bool {
        while nextStroke < strokes.count, strokes[nextStroke].end < from { nextStroke += 1 }
        return nextStroke < strokes.count && strokes[nextStroke].start <= to
    }

    private func share(_ a: GrayFrame, _ b: GrayFrame) -> Double {
        Self.changedShare(a, b, ignored: ignored)
    }

    public static func changedShare(_ a: GrayFrame, _ b: GrayFrame, ignored: [Bool]? = nil) -> Double {
        guard a.pixels.count == b.pixels.count else { return 1 }
        var changed = 0, total = 0
        for i in a.pixels.indices {
            if let ignored, ignored[i] { continue }
            total += 1
            if abs(Int(a.pixels[i]) - Int(b.pixels[i])) > pixelThreshold { changed += 1 }
        }
        return total == 0 ? 0 : Double(changed) / Double(total)
    }

    /// Paints the ignored pixels as background, so a webcam never counts as writing.
    static func blanked(_ frame: GrayFrame, _ ignored: [Bool]?) -> GrayFrame {
        guard let ignored, ignored.count == frame.pixels.count else { return frame }
        var result = frame
        let background = median(frame)
        for i in ignored.indices where ignored[i] { result.pixels[i] = background }
        return result
    }

    private static func median(_ frame: GrayFrame) -> UInt8 {
        var histogram = [Int](repeating: 0, count: 256)
        for p in frame.pixels { histogram[Int(p)] += 1 }
        var seen = 0
        for value in 0..<256 {
            seen += histogram[value]
            if seen * 2 >= frame.pixels.count { return UInt8(value) }
        }
        return 255
    }

    /// The share of pixels that stand out from the background: ink, text or pictures.
    static func inkMask(_ frame: GrayFrame) -> [Bool] {
        let background = Int(median(frame))
        return frame.pixels.map { abs(Int($0) - background) > 40 }
    }

    /// False for an empty board.
    static func hasContent(_ frame: GrayFrame) -> Bool {
        inkMask(frame).lazy.filter { $0 }.count > frame.pixels.count / 500
    }

    /// True if everything written in `earlier` is still there in `later`, so `later` replaces it.
    public static func contains(_ later: GrayFrame, _ earlier: GrayFrame) -> Bool {
        guard later.pixels.count == earlier.pixels.count else { return false }
        let ink = inkMask(earlier)
        var total = 0, lost = 0
        for i in ink.indices where ink[i] {
            total += 1
            if abs(Int(later.pixels[i]) - Int(earlier.pixels[i])) > pixelThreshold { lost += 1 }
        }
        return total > 0 && Double(lost) / Double(total) < 0.05
    }
}

/// Finds the parts of the picture that keep moving for most of a recording (a webcam bubble,
/// a playing video), which would otherwise stop the screen from ever "holding still".
public struct MotionMask {
    static let block = 8
    private var previous: GrayFrame?
    private var moves: [Int] = []
    private var pairs = 0

    public init() {}

    public mutating func add(_ frame: GrayFrame) {
        defer { previous = frame }
        let columns = (frame.width + Self.block - 1) / Self.block
        let rows = (frame.height + Self.block - 1) / Self.block
        if moves.isEmpty { moves = [Int](repeating: 0, count: columns * rows) }
        guard let previous, previous.pixels.count == frame.pixels.count else { return }
        pairs += 1
        var changed = [Int](repeating: 0, count: moves.count)
        for y in 0..<frame.height {
            for x in 0..<frame.width {
                let i = y * frame.width + x
                if abs(Int(frame.pixels[i]) - Int(previous.pixels[i])) > SnapshotDetector.pixelThreshold {
                    changed[(y / Self.block) * columns + x / Self.block] += 1
                }
            }
        }
        for i in moves.indices where changed[i] >= 2 { moves[i] += 1 }
    }

    /// Pixels to ignore, or nil if nothing qualifies. Needs half a minute of video to judge.
    public func ignored(width: Int, height: Int) -> [Bool]? {
        guard pairs >= 60 else { return nil }
        let columns = (width + Self.block - 1) / Self.block
        let core = moves.map { Double($0) / Double(pairs) > 0.5 }
        guard core.contains(true) else { return nil }
        // Take the neighbouring blocks too: the edges of a moving thing move less often.
        let busy = core.indices.map { i in
            (-1...1).contains { dy in
                (-1...1).contains { dx in
                    let column = i % columns + dx
                    let j = i + dy * columns + dx
                    return column >= 0 && column < columns && core.indices.contains(j) && core[j]
                }
            }
        }
        return (0..<width * height).map { i in busy[(i / width / Self.block) * columns + (i % width) / Self.block] }
    }
}

import EventLog
import Foundation
import Library

/// One kept stretch of the recording, played at `speed`.
public struct EditSegment: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var speed: Double

    public init(start: TimeInterval, end: TimeInterval, speed: Double = 1) {
        self.start = start
        self.end = end
        self.speed = speed
    }

    public var duration: TimeInterval { (end - start) / speed }
}

/// What the edited video is made of: kept stretches of the recording, in order. Anything
/// between them is cut. Preview, export and subtitles all use the same one.
public struct EditTimeline: Equatable, Sendable {
    public let segments: [EditSegment]

    public init(segments: [EditSegment]) {
        self.segments = segments
    }

    public var duration: TimeInterval { segments.reduce(0) { $0 + $1.duration } }

    /// The moment of the recording shown at `output` seconds of the edit.
    public func sourceTime(at output: TimeInterval) -> TimeInterval {
        var left = max(0, output)
        for segment in segments {
            if left <= segment.duration { return segment.start + left * segment.speed }
            left -= segment.duration
        }
        return segments.last?.end ?? 0
    }

    /// Where a moment of the recording lands in the edit. A moment that was cut lands where the
    /// edit picks up again.
    public func outputTime(of source: TimeInterval) -> TimeInterval {
        var passed: TimeInterval = 0
        for segment in segments {
            if source < segment.start { return passed }
            if source <= segment.end { return passed + (source - segment.start) / segment.speed }
            passed += segment.duration
        }
        return passed
    }

    public func segment(at output: TimeInterval) -> EditSegment? {
        var left = max(0, output)
        for segment in segments {
            if left < segment.duration { return segment }
            left -= segment.duration
        }
        return segments.last
    }

    /// The words that survive the cuts, with their times in the edit.
    public func words(_ words: [TranscriptWord]) -> [TranscriptWord] {
        words.compactMap { word in
            let middle = (word.start + word.end) / 2
            guard segments.contains(where: { middle >= $0.start && middle <= $0.end }) else { return nil }
            var moved = word
            moved.start = outputTime(of: word.start)
            moved.end = max(moved.start, outputTime(of: word.end))
            return moved
        }
    }
}

// MARK: - Building one

extension EditTimeline {
    /// Silent writing longer than this is sped up (SPEC 4.5).
    public static let silentWritingMinimum: TimeInterval = 8
    /// Strokes closer together than this are one stretch of writing.
    static let writingGap: TimeInterval = 3
    /// Silence kept on each side of a cut pause, so speech isn't clipped.
    static let breath: TimeInterval = 0.15
    static let shortestCut: TimeInterval = 0.5

    public struct Options: Sendable {
        /// Remove filler words and long pauses.
        public var cutFillers: Bool
        /// Speed for long silent writing, or nil to leave it.
        public var silentWritingSpeed: Double?

        public init(cutFillers: Bool = true, silentWritingSpeed: Double? = nil) {
            self.cutFillers = cutFillers
            self.silentWritingSpeed = silentWritingSpeed
        }
    }

    /// The edit of `range` of a recording. `words` must be the spoken words (not a translation),
    /// and `pauses` the silences measured from the sound.
    public static func make(range: ClosedRange<TimeInterval>, words: [TranscriptWord], pauses: [TranscriptPause],
                            strokes: [Stroke], options: Options) -> EditTimeline {
        var writing: [ClosedRange<TimeInterval>] = []
        for stroke in strokes.sorted(by: { $0.start < $1.start }) {
            if let last = writing.last, stroke.start - last.upperBound <= writingGap {
                writing[writing.count - 1] = last.lowerBound...max(last.upperBound, stroke.end)
            } else {
                writing.append(stroke.start...max(stroke.start, stroke.end))
            }
        }

        var fast: [ClosedRange<TimeInterval>] = []
        if options.silentWritingSpeed != nil {
            // The gaps between spoken words, narrowed to the parts where the pen is busy.
            var spokenUntil = range.lowerBound
            let spoken = words.filter { !$0.isFiller }.map { $0.start...max($0.start, $0.end) }
            for word in spoken.sorted(by: { $0.lowerBound < $1.lowerBound }) + [range.upperBound...range.upperBound] {
                for burst in writing {
                    let from = max(spokenUntil, burst.lowerBound), to = min(word.lowerBound, burst.upperBound)
                    if to - from >= silentWritingMinimum { fast.append(from...to) }
                }
                spokenUntil = max(spokenUntil, word.upperBound)
            }
        }

        var cuts: [ClosedRange<TimeInterval>] = []
        if options.cutFillers {
            cuts += words.filter(\.isFiller).map { $0.start...max($0.start, $0.end) }
            // Cutting while the pen moves would make the board jump, and sped-up writing is
            // already dealt with. The rest of a pause can go.
            let drawing = strokes.map { max(0, $0.start - breath)...max($0.start, $0.end) + breath }
            let protected = (drawing + fast).sorted { $0.lowerBound < $1.lowerBound }
            for pause in pauses where pause.duration > 2 * breath {
                var from = pause.start + breath
                let to = pause.start + pause.duration - breath
                for busy in protected where busy.upperBound > from && busy.lowerBound < to {
                    if busy.lowerBound - from >= shortestCut { cuts.append(from...busy.lowerBound) }
                    from = max(from, busy.upperBound)
                }
                if to - from >= shortestCut { cuts.append(from...to) }
            }
        }

        // Split the range at every boundary and decide each piece by its middle.
        var edges: Set<TimeInterval> = [range.lowerBound, range.upperBound]
        for interval in cuts + fast {
            for edge in [interval.lowerBound, interval.upperBound] where range.contains(edge) { edges.insert(edge) }
        }
        let sorted = edges.sorted()
        var segments: [EditSegment] = []
        for (start, end) in zip(sorted, sorted.dropFirst()) {
            let middle = (start + end) / 2
            if cuts.contains(where: { $0.contains(middle) }) { continue }
            let speed = fast.contains(where: { $0.contains(middle) }) ? options.silentWritingSpeed ?? 1 : 1
            if let last = segments.last, last.speed == speed, start - last.end < 0.001 {
                segments[segments.count - 1].end = end
            } else {
                segments.append(EditSegment(start: start, end: end, speed: speed))
            }
        }
        // Slivers between two cuts would only be heard as clicks.
        return EditTimeline(segments: segments.filter { $0.end - $0.start >= 0.08 })
    }
}

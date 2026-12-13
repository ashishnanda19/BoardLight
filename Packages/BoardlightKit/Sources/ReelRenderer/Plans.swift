import CoreGraphics
import EventLog
import Foundation
import Library

/// The parts of a class folder that go into a finished video.
public struct ClassMaterial: Sendable {
    public var movie: URL
    public var duration: TimeInterval
    public var transcript: Transcript?
    public var events: EventLogDocument?
    /// Draw the pointer: only when it was left out of the video.
    public var drawsPointer: Bool

    public init(movie: URL, duration: TimeInterval, transcript: Transcript?, events: EventLogDocument?, drawsPointer: Bool) {
        self.movie = movie
        self.duration = duration
        self.transcript = transcript
        self.events = events
        self.drawsPointer = drawsPointer
    }

    public init(folder: URL, meta: LectureMeta) {
        self.init(movie: folder.appending(path: LectureFolders.movieName), duration: meta.duration,
                  transcript: Transcript.read(from: folder),
                  events: try? EventLogDocument.read(from: folder.appending(path: "events.json")),
                  drawsPointer: meta.pointerHidden == true)
    }

    /// The words as spoken, whose times decide what is cut.
    public var spoken: [TranscriptWord] {
        transcript?.words(.hinglish) ?? transcript?.words(.hindi) ?? []
    }

    private func captions(_ script: CaptionScript, _ timeline: EditTimeline, _ range: ClosedRange<TimeInterval>) -> CaptionTrack? {
        guard let words = transcript?.words(script) ?? transcript?.words(.hinglish) else { return nil }
        let inside = words.filter { range.contains(($0.start + $0.end) / 2) }
        // A translation's word times are only rough, so its words are moved, never dropped.
        let timed = script == .english
            ? inside.map { TranscriptWord(text: $0.text, start: timeline.outputTime(of: $0.start), end: timeline.outputTime(of: $0.end)) }
            : timeline.words(inside)
        return CaptionTrack(words: timed)
    }

    /// .srt text that matches an edited video.
    public func subtitles(_ script: CaptionScript, for timeline: EditTimeline) -> String {
        guard let track = captions(script, timeline, 0...max(duration, 0.1)) else { return "" }
        return Transcript(model: transcript?.model ?? "", words: [script: track.lines.flatMap(\.words)]).srt(script)
    }

    private var pointer: PointerPath? { drawsPointer ? events.map { PointerPath(events: $0.events) } : nil }

    /// One reel: fillers and pauses gone, the upright window following the pen.
    public func reel(_ range: ClosedRange<TimeInterval>, title: String?, script: CaptionScript, captionScale: Double = 1,
                     smallAndMarked: Bool = false) -> RenderPlan {
        let timeline = EditTimeline.make(range: range, words: spoken, pauses: transcript?.pauses ?? [],
                                         strokes: events?.strokes ?? [], options: .init())
        let aspect = events.map { Double($0.capture.width) / Double(max(1, $0.capture.height)) } ?? 1.6
        return RenderPlan(
            timeline: timeline,
            size: smallAndMarked ? RenderPlan.smallReelSize : RenderPlan.reelSize,
            camera: .following(events: events?.events ?? [], strokes: events?.strokes ?? [], range: range, aspect: aspect),
            pointer: pointer, captions: captions(script, timeline, range), captionScale: captionScale,
            title: title, watermark: smallAndMarked)
    }

    public struct FullOptions: Equatable, Sendable {
        public var cutFillers: Bool
        /// Speed for long silent writing: 1.5 or 2.
        public var speed: Double
        public var burnInCaptions: Bool
        public var captionScale: Double
        public var script: CaptionScript

        public init(cutFillers: Bool, speed: Double, burnInCaptions: Bool, captionScale: Double = 1, script: CaptionScript) {
            self.cutFillers = cutFillers
            self.speed = speed
            self.burnInCaptions = burnInCaptions
            self.captionScale = captionScale
            self.script = script
        }
    }

    public func fullTimeline(cutFillers: Bool, speed: Double) -> EditTimeline {
        EditTimeline.make(range: 0...max(duration, 0.1), words: spoken, pauses: transcript?.pauses ?? [],
                          // Without words there is no telling silent writing from a silent transcript.
                          strokes: events?.strokes ?? [],
                          options: .init(cutFillers: cutFillers, silentWritingSpeed: transcript == nil ? nil : speed))
    }

    /// The whole class, edited (SPEC 4.5).
    public func full(_ options: FullOptions) -> RenderPlan {
        let timeline = fullTimeline(cutFillers: options.cutFillers, speed: options.speed)
        return RenderPlan(
            timeline: timeline,
            camera: events.map { .zoomingOnWriting(events: $0.events, strokes: $0.strokes) } ?? .whole,
            pointer: pointer,
            captions: options.burnInCaptions ? captions(options.script, timeline, 0...max(duration, 0.1)) : nil,
            captionScale: options.captionScale)
    }
}

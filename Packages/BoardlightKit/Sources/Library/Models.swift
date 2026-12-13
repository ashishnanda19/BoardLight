import Foundation

// MARK: - Captions

/// The three caption scripts. English technical words stay in Latin script in every mode.
public enum CaptionScript: String, CaseIterable, Codable, Sendable, Identifiable {
    case hinglish, hindi, english
    public var id: String { rawValue }

    /// The label shown on the script toggle.
    public var toggleTitle: String {
        switch self {
        case .hinglish: "Hinglish"
        case .hindi: "हिंदी"
        case .english: "English"
        }
    }

    public var spokenName: String {
        switch self {
        case .hinglish: "Hinglish"
        case .hindi: "Hindi"
        case .english: "English"
        }
    }
}

// MARK: - Lecture

/// Which board sketch a lecture's placeholder thumbnail shows (Milestone 1 only).
public enum BoardTopic: String, Codable, Sendable, CaseIterable {
    case recursion, physics, sql, trigonometry, complexity, chemistry, empty
}

public enum ProcessingStep: Int, CaseIterable, Codable, Sendable, Identifiable {
    case transcribing, findingBoard, writingNotes, cuttingReels
    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .transcribing: "Listening to your class"
        case .findingBoard: "Finding the board moments"
        case .writingNotes: "Writing your notes"
        case .cuttingReels: "Cutting your reels"
        }
    }
}

public enum FailureReason: String, Codable, Sendable {
    case transcriptionFailed, renderFailed, diskFull, offline

    public var message: String {
        switch self {
        case .transcriptionFailed: "We couldn't hear enough speech to transcribe. Check the microphone and try again."
        case .renderFailed: "One reel couldn't be rendered. Nothing you recorded was lost."
        case .diskFull: "Your Mac ran out of space while saving. Free some space and retry."
        case .offline: "You were offline when AI notes started. Retry when you're back online, or make basic notes."
        }
    }
}

public enum LectureStatus: Hashable, Sendable {
    case processing(step: ProcessingStep, progress: Double, minutesLeft: Int)
    case ready
    /// Video saved; notes, reels and captions haven't been made from it.
    case recorded
    case failed(step: ProcessingStep, reason: FailureReason)

    public var isProcessing: Bool {
        if case .processing = self { return true }
        return false
    }
}

public enum NotesMode: String, Codable, Sendable {
    /// Headings and key points written by the LLM (1 credit).
    case ai
    /// On-device extractive notes (free).
    case basic
}

public struct NotesSection: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var heading: String
    public var keyPoints: [String]
    public var start: TimeInterval
    public var end: TimeInterval
    /// Which sample sketch to show. Recorded classes use `snapshots` instead.
    public var topic: BoardTopic
    /// Board pictures, as paths inside the class folder.
    public var snapshots: [String]

    public init(id: UUID = UUID(), heading: String, keyPoints: [String], start: TimeInterval, end: TimeInterval, topic: BoardTopic, snapshots: [String] = []) {
        self.id = id
        self.heading = heading
        self.keyPoints = keyPoints
        self.start = start
        self.end = end
        self.topic = topic
        self.snapshots = snapshots
    }
}

public enum KeepDecision: String, Codable, Sendable {
    case undecided, kept, discarded
}

public struct Reel: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var duration: TimeInterval
    /// The first caption line in each script.
    public var captions: [CaptionScript: String]
    /// Index of the word shown highlighted in the static preview.
    public var highlightedWord: Int
    public var decision: KeepDecision
    public var topic: BoardTopic
    /// How far into the board the reel crop sits (0...1), so previews differ.
    public var cropFocus: Double
    /// Where a recorded reel stops in the class, and its still. nil for sample data.
    public var end: TimeInterval?
    public var picture: URL?

    public init(id: UUID = UUID(), title: String, start: TimeInterval, duration: TimeInterval, captions: [CaptionScript: String], highlightedWord: Int, decision: KeepDecision = .undecided, topic: BoardTopic, cropFocus: Double) {
        self.id = id
        self.title = title
        self.start = start
        self.duration = duration
        self.captions = captions
        self.highlightedWord = highlightedWord
        self.decision = decision
        self.topic = topic
        self.cropFocus = cropFocus
    }

    public func captionWords(_ script: CaptionScript) -> [String] {
        (captions[script] ?? captions[.hinglish] ?? "").split(separator: " ").map(String.init)
    }
}

/// One item in the transcript panel: a word (maybe a filler) or a long pause.
public enum TranscriptToken: Hashable, Sendable, Identifiable {
    case word(index: Int, text: String, start: TimeInterval, end: TimeInterval, isFiller: Bool)
    case pause(index: Int, start: TimeInterval, duration: TimeInterval)

    public var id: Int {
        switch self {
        case .word(let index, _, _, _, _), .pause(let index, _, _): index
        }
    }

    public var start: TimeInterval {
        switch self {
        case .word(_, _, let start, _, _), .pause(_, let start, _): start
        }
    }
}

public struct TranscriptParagraph: Identifiable, Hashable, Sendable {
    public var id: Int
    public var start: TimeInterval
    public var tokens: [TranscriptToken]
}

public struct Lecture: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var recordedAt: Date
    public var duration: TimeInterval
    public var status: LectureStatus
    public var topic: BoardTopic
    public var notesMode: NotesMode
    public var script: CaptionScript
    public var sections: [NotesSection]
    public var reels: [Reel]
    /// Transcript per script. Missing scripts fall back to Hinglish.
    public var transcripts: [CaptionScript: [TranscriptParagraph]]
    /// Time removed by "Cut fillers and long pauses".
    public var fillerSavings: TimeInterval
    public var noWritingDetected: Bool
    public var notesPageCount: Int
    /// The class folder on disk. nil for sample data.
    public var folder: URL?
    /// The display or window that was recorded.
    public var sourceName: String?
    /// Whether pen and pointer movements were logged.
    public var inputLogged: Bool
    /// Who recorded it, if they were signed in.
    public var creator: Creator?

    public var movieURL: URL? { folder?.appending(path: "original.mov") }

    /// True once a transcript has been made, even if nobody spoke.
    public var isTranscribed = false

    public mutating func apply(_ transcript: Transcript) {
        transcripts = [:]
        for script in CaptionScript.allCases {
            if transcript.words(script) != nil { transcripts[script] = transcript.paragraphs(script) }
        }
        fillerSavings = transcript.cutSavings
        isTranscribed = true
    }

    public mutating func apply(_ document: ReelsDocument, transcript: Transcript?) {
        reels = document.clips.map { clip in
            var captions: [CaptionScript: String] = [:]
            for script in CaptionScript.allCases {
                let words = (transcript?.words(script) ?? []).filter { !$0.isFiller && $0.start >= clip.start && $0.end <= clip.end }
                if !words.isEmpty { captions[script] = words.prefix(8).map(\.text).joined(separator: " ") }
            }
            var reel = Reel(id: clip.id, title: clip.title, start: clip.start, duration: clip.duration, captions: captions,
                            highlightedWord: 0, decision: clip.decision, topic: .empty, cropFocus: 0.5)
            reel.end = clip.end
            reel.picture = clip.picture.flatMap { folder?.appending(path: $0) }
            return reel
        }
    }

    public mutating func apply(_ notes: NotesDocument) {
        sections = notes.sections
        notesMode = notes.mode
        noWritingDetected = notes.noWritingDetected
        notesPageCount = notes.pageCount
    }

    public init(id: UUID = UUID(), title: String, recordedAt: Date, duration: TimeInterval, status: LectureStatus, topic: BoardTopic, notesMode: NotesMode = .ai, script: CaptionScript = .hinglish, sections: [NotesSection] = [], reels: [Reel] = [], transcripts: [CaptionScript: [TranscriptParagraph]] = [:], fillerSavings: TimeInterval = 0, noWritingDetected: Bool = false, notesPageCount: Int = 0, folder: URL? = nil, sourceName: String? = nil, inputLogged: Bool = false) {
        self.id = id
        self.title = title
        self.recordedAt = recordedAt
        self.duration = duration
        self.status = status
        self.topic = topic
        self.notesMode = notesMode
        self.script = script
        self.sections = sections
        self.reels = reels
        self.transcripts = transcripts
        self.fillerSavings = fillerSavings
        self.noWritingDetected = noWritingDetected
        self.notesPageCount = notesPageCount
        self.folder = folder
        self.sourceName = sourceName
        self.inputLogged = inputLogged
    }

    /// Under a minute: too short for reels.
    public var isVeryShort: Bool { duration < 60 }

    public func transcript(_ script: CaptionScript) -> [TranscriptParagraph] {
        transcripts[script] ?? transcripts[.hinglish] ?? []
    }

    public var keptReels: [Reel] { reels.filter { $0.decision == .kept } }
}

// MARK: - Formatting

public enum Format {
    /// 45:12 or 1:02:05.
    public static func duration(_ t: TimeInterval) -> String {
        let total = Int(t.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "3 min 40 s"
    public static func savings(_ t: TimeInterval) -> String {
        let total = Int(t.rounded())
        let m = total / 60, s = total % 60
        if m == 0 { return "\(s) s" }
        return s == 0 ? "\(m) min" : "\(m) min \(s) s"
    }

    /// "Today, 10:30", "Yesterday, 18:05", "Mon 8 Dec, 09:15"
    public static func recordedDate(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today, \(time)" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "Yesterday, \(time)" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + ", " + time
    }

    public static func longDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year())
    }
}

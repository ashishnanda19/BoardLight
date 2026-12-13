import Foundation

public struct TranscriptWord: Codable, Hashable, Sendable {
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var isFiller: Bool

    public init(text: String, start: TimeInterval, end: TimeInterval, isFiller: Bool = false) {
        self.text = text
        self.start = start
        self.end = end
        self.isFiller = isFiller
    }
}

/// A stretch of silence long enough to be worth cutting.
public struct TranscriptPause: Codable, Hashable, Sendable {
    public var start: TimeInterval
    public var duration: TimeInterval

    public init(start: TimeInterval, duration: TimeInterval) {
        self.start = start
        self.duration = duration
    }
}

/// transcript.json inside a class folder (SPEC 4.7).
public struct Transcript: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "transcript.json"

    public var version: Int
    public var model: String
    /// Keyed by `CaptionScript.rawValue`, so a script can be added later without a new format.
    public var words: [String: [TranscriptWord]]
    public var pauses: [TranscriptPause]

    public init(model: String, words: [CaptionScript: [TranscriptWord]], pauses: [TranscriptPause] = []) {
        self.version = Self.currentVersion
        self.model = model
        self.words = Dictionary(uniqueKeysWithValues: words.map { ($0.key.rawValue, $0.value) })
        self.pauses = pauses
    }

    public func words(_ script: CaptionScript) -> [TranscriptWord]? { words[script.rawValue] }
    public mutating func setWords(_ new: [TranscriptWord], for script: CaptionScript) { words[script.rawValue] = new }

    public var isEmpty: Bool { words.values.allSatisfy(\.isEmpty) }

    public static func read(from folder: URL) -> Transcript? {
        guard let data = try? Data(contentsOf: folder.appending(path: fileName)) else { return nil }
        return try? JSONDecoder().decode(Transcript.self, from: data)
    }

    public func write(to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: folder.appending(path: Self.fileName), options: .atomic)
    }

    /// Time that cutting the filler words and long pauses would save.
    public var cutSavings: TimeInterval {
        let base = words(.hinglish) ?? []
        // A short breath is left in each pause.
        let silence = pauses.reduce(0) { $0 + max(0, $1.duration - 0.3) }
        return silence + base.filter(\.isFiller).reduce(0) { $0 + ($1.end - $1.start) }
    }

    // MARK: Panel

    /// Words and pauses in time order, broken into readable paragraphs.
    public func paragraphs(_ script: CaptionScript) -> [TranscriptParagraph] {
        guard let words = words(script) else { return [] }
        var result: [TranscriptParagraph] = []
        var tokens: [TranscriptToken] = []
        var wordCount = 0
        var index = 0
        var nextPause = 0
        let sorted = pauses.sorted { $0.start < $1.start }

        func close() {
            guard let first = tokens.first else { return }
            result.append(TranscriptParagraph(id: result.count, start: first.start, tokens: tokens))
            tokens = []
            wordCount = 0
        }
        func addPauses(before time: TimeInterval) {
            while nextPause < sorted.count, sorted[nextPause].start < time {
                let pause = sorted[nextPause]
                tokens.append(.pause(index: index, start: pause.start, duration: pause.duration))
                index += 1
                nextPause += 1
                if wordCount >= 8 { close() }
            }
        }
        for word in words {
            addPauses(before: (word.start + word.end) / 2)
            tokens.append(.word(index: index, text: word.text, start: word.start, end: word.end, isFiller: word.isFiller))
            index += 1
            wordCount += 1
            if (wordCount >= 14 && Self.endsSentence(word.text)) || wordCount >= 32 { close() }
        }
        addPauses(before: .greatestFiniteMagnitude)
        close()
        return result
    }

    static func endsSentence(_ word: String) -> Bool {
        word.last.map { ".?!।".contains($0) } ?? false
    }

    // MARK: Subtitles

    /// SubRip: short cues that break at pauses and sentence ends.
    public func srt(_ script: CaptionScript) -> String {
        var cues: [[TranscriptWord]] = []
        var cue: [TranscriptWord] = []
        for word in words(script) ?? [] {
            if let last = cue.last, let first = cue.first {
                let length = cue.reduce(word.text.count) { $0 + $1.text.count + 1 }
                if cue.count >= 8 || length > 42 || word.start - last.end > 0.6
                    || word.end - first.start > 5 || Self.endsSentence(last.text) {
                    cues.append(cue)
                    cue = []
                }
            }
            cue.append(word)
        }
        if !cue.isEmpty { cues.append(cue) }

        return cues.enumerated().map { number, cue in
            let start = cue[0].start
            var end = max(cue[cue.count - 1].end, start + 0.4)
            // Never overlap the next cue.
            if number + 1 < cues.count { end = max(start, min(end, cues[number + 1][0].start)) }
            return "\(number + 1)\n\(Self.timestamp(start)) --> \(Self.timestamp(end))\n\(cue.map(\.text).joined(separator: " "))\n"
        }.joined(separator: "\n")
    }

    static func timestamp(_ time: TimeInterval) -> String {
        let ms = Int((max(0, time) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}

// MARK: - Service

public enum TranscriptionStage: Equatable, Sendable {
    /// 0...1.
    case downloading(Double)
    case loadingModel
    case transcribing(Double)
    /// Looking through the video for board snapshots. 0...1.
    case findingBoard(Double)
    case writingNotes
    case cuttingReels(Double)
}

/// What the app needs from a speech-to-text engine.
public protocol TranscriptionService: Sendable {
    func isDownloaded(model: String) -> Bool
    /// Hinglish and Hindi words, fillers and pauses.
    func transcribe(movie: URL, model: String, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> Transcript
    /// English words for the same recording.
    func translate(movie: URL, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> [TranscriptWord]
    /// The model `translate` uses.
    var translationModel: String { get }
}

import Foundation
import WhisperKit

/// How both the app and `boardlight-asr` run Whisper. Three defaults go wrong on Hindi, found
/// with the Milestone 4 test clips:
///
/// - Language was detected per chunk and some Hindi came out in Urdu script, so one language is
///   chosen for the whole recording.
/// - The "too repetitive" check rejects correct Devanagari (ratio about 2.5 against a limit of
///   2.4), then retries at random.
/// - A chunk can produce at most 224 tokens, which 30 seconds of Hindi can exceed, silently losing
///   the rest, so chunks are kept short.
enum WhisperDecoding {
    static let shortestChunk = 8.0
    static let longestChunk = 14.0

    struct Word {
        var text: String
        var start: Double
        var end: Double
    }

    /// Splits at the quietest moment between `shortestChunk` and `longestChunk` seconds.
    static func chunks(_ samples: [Float], sampleRate: Int) -> [Range<Int>] {
        let longest = Int(longestChunk * Double(sampleRate))
        let shortest = Int(shortestChunk * Double(sampleRate))
        let window = sampleRate / 5
        var result: [Range<Int>] = []
        var start = 0
        while samples.count - start > longest {
            var cut = start + longest
            var quietest = Float.greatestFiniteMagnitude
            for candidate in stride(from: start + shortest, through: start + longest - window, by: window / 2) {
                var energy: Float = 0
                for sample in samples[candidate..<candidate + window] { energy += sample * sample }
                if energy < quietest {
                    quietest = energy
                    cut = candidate + window / 2
                }
            }
            result.append(start..<cut)
            start = cut
        }
        if start < samples.count { result.append(start..<samples.count) }
        return result
    }

    /// "hi" unless every sampled stretch is English. Hindi and Urdu sound the same, and forcing
    /// Hindi on an all-English recording returns nothing.
    static func language(_ whisper: WhisperKit, _ samples: [Float], _ chunks: [Range<Int>]) async throws -> String {
        let count = min(5, chunks.count)
        for i in 0..<count {
            let chunk = chunks[i * chunks.count / count]
            if try await whisper.detectLangauge(audioArray: Array(samples[chunk])).language != "en" { return "hi" }
        }
        return "en"
    }

    /// `language` nil chooses between Hindi and English. `progress` gets 0...1.
    static func run(_ whisper: WhisperKit, samples: [Float], task: DecodingTask, language: String?,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> [Word] {
        let rate = WhisperKit.sampleRate
        let pieces = chunks(samples, sampleRate: rate)
        guard !pieces.isEmpty else { return [] }
        let chosen: String
        if let language { chosen = language } else { chosen = try await self.language(whisper, samples, pieces) }

        var options = DecodingOptions(task: task, language: chosen, detectLanguage: false,
                                      skipSpecialTokens: true, wordTimestamps: true)
        // Still catches runaway repetition, which compresses far better than real Hindi.
        options.compressionRatioThreshold = 4.5

        let cancelled = CancelFlag()
        var words: [Word] = []
        let batchSize = 8
        for first in stride(from: 0, to: pieces.count, by: batchSize) {
            try Task.checkCancellation()
            let batch = Array(pieces[first..<min(first + batchSize, pieces.count)])
            let results = await withTaskCancellationHandler {
                await whisper.transcribeWithResults(audioArrays: batch.map { Array(samples[$0]) }, decodeOptions: options,
                                                    callback: { _ in cancelled.isSet ? false : nil })
            } onCancel: {
                cancelled.set()
            }
            try Task.checkCancellation()
            for (piece, result) in zip(batch, results) {
                let offset = Double(piece.lowerBound) / Double(rate)
                let length = Double(piece.count) / Double(rate)
                for word in try result.get().flatMap(\.segments).flatMap({ $0.words ?? [] }) {
                    let text = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
                    let start = Double(word.start)
                    // Words "heard" after the chunk ends are invented from the padding.
                    guard !text.isEmpty, start < length else { continue }
                    words.append(Word(text: text, start: offset + start, end: offset + min(length, max(start, Double(word.end)))))
                }
            }
            progress(Double(min(first + batchSize, pieces.count)) / Double(pieces.count))
        }
        return words.sorted { $0.start < $1.start }
    }
}

private final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

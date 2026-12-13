import Foundation
import Library

/// Finds filler words and long silences (SPEC 4.2). They are only marked; nothing is cut here.
public enum CutCandidates {
    public static let minimumPause = 1.2

    private static let fillers: Set<String> = [
        "um", "umm", "ummm", "uh", "uhh", "hmm", "matlab", "toh", "haan", "basically", "so",
        "मतलब", "तो", "हां", "हाँ", "बेसिकली", "सो", "अम्म", "उम्म", "हम्म",
    ]

    public static func markFillers(_ words: [TranscriptWord]) -> [TranscriptWord] {
        var result = words
        let keys = words.map { plain($0.text) }
        for i in result.indices where fillers.contains(keys[i]) && !meansSomething(keys, at: i) {
            result[i].isFiller = true
        }
        for i in result.indices.dropLast()
        where (keys[i] == "you" && keys[i + 1] == "know") || (keys[i] == "यू" && keys[i + 1] == "नो") {
            result[i].isFiller = true
            result[i + 1].isFiller = true
        }
        return result
    }

    private static let beforeMeaning: Set<String> = [
        "ka", "ke", "ki", "iska", "uska", "iske", "uske", "inka", "unka", "kya", "koi",
        "का", "के", "की", "इसका", "उसका", "इसके", "उसके", "इनका", "उनका", "क्या", "कोई",
    ]
    private static let afterMeaning: Set<String> = [
        "hai", "hota", "kya", "samajh", "nikalta", "है", "होता", "क्या", "समझ", "निकलता",
    ]

    /// "Recursion ka matlab hai" is about what a word means: cutting it would break the sentence.
    private static func meansSomething(_ keys: [String], at i: Int) -> Bool {
        guard keys[i] == "matlab" || keys[i] == "मतलब" else { return false }
        return (i > 0 && beforeMeaning.contains(keys[i - 1])) || (i + 1 < keys.count && afterMeaning.contains(keys[i + 1]))
    }

    private static func plain(_ word: String) -> String {
        HinglishText.strictWords(word).joined(separator: " ")
    }

    /// Silences of at least `minimumPause` seconds, measured from the sound itself because
    /// Whisper's word times often stretch across a silence.
    public static func pauses(samples: [Float], sampleRate: Double) -> [TranscriptPause] {
        let window = max(1, Int(sampleRate * 0.05))
        guard samples.count >= window else { return [] }
        let levels: [Float] = stride(from: 0, to: samples.count - window + 1, by: window).map { start in
            var sum: Float = 0
            for sample in samples[start..<start + window] { sum += sample * sample }
            return (sum / Float(window)).squareRoot()
        }
        let sorted = levels.sorted()
        let floor = sorted[sorted.count / 10]
        let loud = sorted[sorted.count * 9 / 10]
        // Above the room noise, but well below speech.
        let threshold = max(0.003, min(floor * 3, loud * 0.2))

        var result: [TranscriptPause] = []
        var quietSince: Int?
        for i in 0...levels.count {
            if i < levels.count, levels[i] < threshold {
                if quietSince == nil { quietSince = i }
            } else if let start = quietSince {
                let duration = Double(i - start) * 0.05
                if duration >= minimumPause {
                    result.append(TranscriptPause(start: Double(start) * 0.05, duration: duration))
                }
                quietSince = nil
            }
        }
        return result
    }
}

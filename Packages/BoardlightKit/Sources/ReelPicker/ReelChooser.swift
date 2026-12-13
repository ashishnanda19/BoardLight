import EventLog
import Foundation
import Library
import Sections

/// A spoken sentence: clips start and end on these (SPEC 4.4).
public struct Sentence: Equatable, Sendable {
    public var words: [TranscriptWord]
    public var start: TimeInterval { words.first?.start ?? 0 }
    public var end: TimeInterval { words.last?.end ?? 0 }
    public var text: String { words.map(\.text).joined(separator: " ") }

    public static func split(_ words: [TranscriptWord]) -> [Sentence] {
        var result: [Sentence] = []
        var current: [TranscriptWord] = []
        for word in words {
            // A silence or sheer length ends a sentence when punctuation doesn't.
            if let last = current.last, word.start - last.end > 0.7 || current.count >= 40 {
                result.append(Sentence(words: current))
                current = []
            }
            current.append(word)
            if word.text.last.map({ ".?!।".contains($0) }) == true {
                result.append(Sentence(words: current))
                current = []
            }
        }
        if !current.isEmpty { result.append(Sentence(words: current)) }
        return result
    }
}

/// A run of sentences, first to last inclusive.
public struct Choice: Equatable, Sendable {
    public var first: Int
    public var last: Int
    public var title: String?

    public init(first: Int, last: Int, title: String? = nil) {
        self.first = first
        self.last = last
        self.title = title
    }
}

/// Picks clips on the Mac by what a good short explanation tends to look like.
public enum ReelChooser {
    public static let length: ClosedRange<TimeInterval> = 20...60
    public static let most = 5

    /// Three for a short class, up to five for a long one.
    public static func wanted(forDuration duration: TimeInterval) -> Int {
        duration < 60 ? 0 : min(most, max(3, Int(duration / 600) + 3))
    }

    private static let questions = ["?", "kyun", "kyu ", "kyon", "kaise", "why ", "how ", "क्यों", "कैसे"]
    private static let hooks = ["trick", "important", "remember", "yaad", "secret", "mistake", "galti", "shortcut", "exam",
                                "interview", "samjho", "socho", "याद", "ध्यान", "trick yeh"]
    private static let openers: Set<String> = ["ab", "chalo", "aaj", "now", "next", "let's", "lets", "dekho", "suppose", "maan",
                                               "toh", "अब", "चलो", "आज", "देखो"]
    private static let joiners: Set<String> = ["and", "so", "but", "because", "then", "also", "aur", "lekin", "kyunki", "isliye",
                                               "phir", "fir", "और", "लेकिन", "क्योंकि", "इसलिए", "फिर", "तो"]

    static func score(_ sentences: [Sentence], _ first: Int, _ last: Int, strokes: [Stroke]) -> Double {
        let start = sentences[first].start, end = sentences[last].end
        let duration = max(end - start, 1)
        let text = sentences[first...last].map(\.text).joined(separator: " ").lowercased() + " "

        var score = min(3, Double(hooks.filter(text.contains).count))
        if questions.contains(where: text.contains) { score += 1.5 }
        let opening = Words.key(sentences[first].words.first?.text ?? "")
        // A clip should not begin in the middle of an argument.
        if joiners.contains(opening) { score -= 2 }
        if openers.contains(opening) { score += 1 }

        let writing = strokes.reduce(0) { $0 + max(0, min($1.end, end) - max($1.start, start)) }
        score += 2 * min(1, writing / duration * 2)
        let speaking = sentences[first...last].reduce(0) { $0 + $1.end - $1.start }
        score += min(1, speaking / duration)
        // Ending where the teacher paused sounds finished.
        if last + 1 == sentences.count || sentences[last + 1].start - end > 0.8 { score += 0.5 }
        return score - abs(duration - 35) / 40
    }

    /// Up to `count` clips that don't overlap each other or `taken`, in the order they were taught.
    public static func pick(_ sentences: [Sentence], strokes: [Stroke], count: Int,
                            avoiding taken: [ClosedRange<TimeInterval>] = []) -> [Choice] {
        guard count > 0 else { return [] }
        var best: [Choice] = []
        // In a short class, long clips would leave no room for the others: try shorter ones.
        for longest in [length.upperBound, 35, 26] {
            var candidates: [(choice: Choice, score: Double)] = []
            for first in sentences.indices {
                for last in first..<sentences.count {
                    let duration = sentences[last].end - sentences[first].start
                    if duration > longest { break }
                    guard duration >= length.lowerBound else { continue }
                    candidates.append((Choice(first: first, last: last), score(sentences, first, last, strokes: strokes)))
                }
            }
            var chosen: [Choice] = []
            var used = taken
            for candidate in candidates.sorted(by: { $0.score > $1.score }) where chosen.count < count {
                let span = sentences[candidate.choice.first].start...sentences[candidate.choice.last].end
                if used.contains(where: { $0.lowerBound < span.upperBound && span.lowerBound < $0.upperBound }) { continue }
                used.append(span)
                chosen.append(candidate.choice)
            }
            if chosen.count > best.count { best = chosen }
            if best.count >= min(count, 3) { break }
        }
        return best.sorted { $0.first < $1.first }
    }

    /// The words a clip uses more than the rest of the class does.
    public static func title(_ sentences: [Sentence], _ choice: Choice) -> String {
        var inside: [String: Int] = [:], whole: [String: Int] = [:]
        var order: [String] = []
        for (i, sentence) in sentences.enumerated() {
            for word in sentence.words {
                guard let key = Words.content(word.text) else { continue }
                whole[key, default: 0] += 1
                if (choice.first...choice.last).contains(i) {
                    if inside[key] == nil { order.append(key) }
                    inside[key, default: 0] += 1
                }
            }
        }
        func weight(_ key: String) -> Double { Double(inside[key]!) * Double(inside[key]!) / Double(whole[key]!) }
        var chosen: [String] = []
        for key in order.sorted(by: { weight($0) > weight($1) }) where chosen.count < 3 {
            if !chosen.contains(where: { $0 == key + "s" || key == $0 + "s" }) { chosen.append(key) }
        }
        let title = order.filter(chosen.contains).joined(separator: " ")
        return title.isEmpty ? "Class clip" : title.prefix(1).uppercased() + title.dropFirst()
    }
}

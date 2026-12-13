import Foundation
import Library

/// One stretch of the class about one thing.
public struct SectionRange: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var words: [TranscriptWord]
    /// Indexes into the snapshot times passed in.
    public var snapshots: [Int]
}

/// Splits a lecture where the topic changes (SPEC 4.3), using the words and the board timing.
public enum SectionSplitter {
    /// Roughly one section for this many seconds.
    static let typicalLength: TimeInterval = 360
    static let mostSections = 10
    static let window: TimeInterval = 90

    private static let cues = [
        "next", "now let's", "now we", "moving on", "second", "third", "another", "ab ", "chalo", "agla", "agle", "next topic",
        "अब ", "चलो", "अगला", "अगले",
    ]

    public static func split(words: [TranscriptWord], duration: TimeInterval, snapshotTimes: [TimeInterval]) -> [SectionRange] {
        let end = max(duration, words.last?.end ?? 0)
        let wanted = max(1, min(mostSections, Int((end / typicalLength).rounded()), words.count / 60))
        let boundaries = wanted > 1 ? choose(wanted - 1, words: words, end: end, snapshotTimes: snapshotTimes) : []

        let edges = [0] + boundaries + [end]
        return zip(edges, edges.dropFirst()).enumerated().map { number, pair in
            let (from, to) = pair
            let last = number == edges.count - 2
            return SectionRange(
                start: from, end: to,
                words: words.filter { $0.start >= from && (last || $0.start < to) },
                // A board finished just as the next part begins still belongs to this one.
                snapshots: snapshotTimes.indices.filter {
                    (number == 0 || snapshotTimes[$0] > from) && (last || snapshotTimes[$0] <= to)
                })
        }
    }

    /// The `count` best places to cut: where the vocabulary changes most, helped by pauses,
    /// finished boards and phrases that announce something new.
    private static func choose(_ count: Int, words: [TranscriptWord], end: TimeInterval, snapshotTimes: [TimeInterval]) -> [TimeInterval] {
        let shortest = end / Double((count + 1) * 2) - 1
        let content = words.compactMap { word in Words.content(word.text).map { (word.start, $0) } }
        var candidates: [(time: TimeInterval, score: Double)] = []

        for i in words.indices.dropFirst() {
            let before = words[i - 1]
            let gap = words[i].start - before.end
            let sentenceEnd = before.text.last.map { ".?!।".contains($0) } ?? false
            guard sentenceEnd || gap >= 0.6 else { continue }
            let time = words[i].start
            guard time >= shortest, end - time >= shortest else { continue }

            var score = 1 - similarity(bag(content, from: time - window, to: time), bag(content, from: time, to: time + window))
            if gap >= 1.2 { score += 0.1 }
            if snapshotTimes.contains(where: { $0 <= time && time - $0 < 20 }) { score += 0.15 }
            let next = words[i..<min(i + 3, words.count)].map { Words.key($0.text) }.joined(separator: " ") + " "
            if cues.contains(where: next.hasPrefix) { score += 0.25 }
            candidates.append((time, score))
        }

        var chosen: [TimeInterval] = []
        for candidate in candidates.sorted(by: { $0.score > $1.score }) where chosen.count < count {
            if chosen.allSatisfy({ abs($0 - candidate.time) >= shortest }) { chosen.append(candidate.time) }
        }
        return chosen.sorted()
    }

    private static func bag(_ content: [(TimeInterval, String)], from: TimeInterval, to: TimeInterval) -> [String: Double] {
        var result: [String: Double] = [:]
        for (time, word) in content where time >= from && time < to { result[word, default: 0] += 1 }
        return result
    }

    private static func similarity(_ a: [String: Double], _ b: [String: Double]) -> Double {
        let dot = a.reduce(0) { $0 + $1.value * (b[$1.key] ?? 0) }
        let size = (a.values.reduce(0) { $0 + $1 * $1 } * b.values.reduce(0) { $0 + $1 * $1 }).squareRoot()
        return size == 0 ? 0 : dot / size
    }
}

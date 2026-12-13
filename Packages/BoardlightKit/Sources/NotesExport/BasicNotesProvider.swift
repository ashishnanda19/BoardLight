import Foundation
import Library
import Sections

/// Notes made on the device by picking the sentences that carry the most of each section.
/// It costs nothing and nothing leaves the Mac. It quotes the class; it does not rewrite it.
public struct BasicNotesProvider: NotesProvider {
    public var mode: NotesMode { .basic }
    public init() {}

    static let mostPoints = 6
    static let longestPoint = 26

    private static let cues = [
        "important", "remember", "definition", "formula", "example", "means", "called", "because", "first", "rule", "note",
        "yaad", "kehte", "kyunki", "isliye", "matlab yeh", "याद", "कहते", "क्योंकि", "इसलिए", "परिभाषा", "उदाहरण",
    ]

    public func write(_ sections: [SectionText], title: String, script: CaptionScript) async throws -> [WrittenSection] {
        let bags = sections.map { section in
            section.words.compactMap { Words.content($0.text) }.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        }
        return sections.indices.map { i in
            WrittenSection(heading: heading(sections[i], bags: bags, index: i), keyPoints: keyPoints(sections[i], bag: bags[i]))
        }
    }

    /// The two or three words this section uses that the others don't.
    private func heading(_ section: SectionText, bags: [[String: Int]], index: Int) -> String {
        let bag = bags[index]
        var first: [String: Int] = [:]
        for (position, word) in section.words.enumerated() {
            if let key = Words.content(word.text), first[key] == nil { first[key] = position }
        }
        func weight(_ word: String) -> Double {
            let elsewhere = bags.indices.filter { $0 != index && bags[$0][word] != nil }.count
            return Double(bag[word] ?? 0) * log(Double(bags.count + 1) / Double(elsewhere + 1) + 0.5)
        }
        var chosen: [String] = []
        let ranked = bag.keys.filter { (bag[$0] ?? 0) >= 2 }
            .sorted { (weight($0), first[$1] ?? 0) > (weight($1), first[$0] ?? 0) }
        for word in ranked where chosen.count < 3 {
            // "element" and "elements" are one word.
            if !chosen.contains(where: { $0 == word + "s" || word == $0 + "s" }) { chosen.append(word) }
        }
        let top = chosen
            .sorted { (first[$0] ?? 0) < (first[$1] ?? 0) }
        guard !top.isEmpty else { return "Part \(index + 1)" }
        return Self.capitalised(top.joined(separator: ", "))
    }

    private func keyPoints(_ section: SectionText, bag: [String: Int]) -> [String] {
        let sentences = Self.sentences(section.words)
        struct Candidate {
            var order: Int
            var text: String
            var words: Set<String>
            var score: Double
        }
        let candidates: [Candidate] = sentences.enumerated().compactMap { order, sentence in
            let words = sentence.filter { !$0.isFiller }
            let content = Set(words.compactMap { Words.content($0.text) })
            guard words.count >= 4, !content.isEmpty else { return nil }
            var text = words.prefix(Self.longestPoint).map(\.text).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:।."))
            if words.count > Self.longestPoint { text += "…" }
            var score = content.reduce(0) { $0 + log(1 + Double(bag[$1] ?? 0)) } / Double(words.count).squareRoot()
            let lower = text.lowercased()
            if Self.cues.contains(where: lower.contains) { score *= 1.3 }
            if words.count < 6 { score *= 0.6 }
            return Candidate(order: order, text: Self.capitalised(text), words: content, score: score)
        }
        let wanted = min(Self.mostPoints, max(3, candidates.count / 5))
        var chosen: [Candidate] = []
        for candidate in candidates.sorted(by: { $0.score > $1.score }) where chosen.count < wanted {
            let repeats = chosen.contains { other in
                let shared = Double(other.words.intersection(candidate.words).count)
                return shared / Double(other.words.union(candidate.words).count) > 0.6
            }
            if !repeats { chosen.append(candidate) }
        }
        return chosen.sorted { $0.order < $1.order }.map(\.text)
    }

    /// Whisper usually punctuates; a long pause or sheer length ends a sentence too.
    static func sentences(_ words: [TranscriptWord]) -> [[TranscriptWord]] {
        var result: [[TranscriptWord]] = []
        var current: [TranscriptWord] = []
        for word in words {
            if let last = current.last, word.start - last.end > 0.8 {
                result.append(current)
                current = []
            } else if current.count >= 30 {
                // Too long with no full stop: break after a comma, so no point starts mid-phrase.
                let comma = current.lastIndex { $0.text.hasSuffix(",") }
                let end = comma.flatMap { $0 >= 7 ? $0 + 1 : nil } ?? current.count
                result.append(Array(current[..<end]))
                current.removeFirst(end)
            }
            current.append(word)
            if word.text.last.map({ ".?!।".contains($0) }) == true {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func capitalised(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

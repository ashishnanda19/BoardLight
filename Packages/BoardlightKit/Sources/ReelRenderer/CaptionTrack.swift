import Foundation
import Library

/// Short lines of captions, with the word being spoken marked. Times are the edit's.
public struct CaptionTrack: Sendable {
    public struct Line: Equatable, Sendable {
        public var words: [TranscriptWord]
        /// How long the line stays up.
        public var start, end: TimeInterval
    }

    public private(set) var lines: [Line]

    static let maximumWords = 4
    static let maximumLetters = 24

    public init(words: [TranscriptWord]) {
        var groups: [[TranscriptWord]] = []
        var current: [TranscriptWord] = []
        for word in words where !word.text.isEmpty {
            if let last = current.last {
                let letters = current.reduce(0) { $0 + $1.text.count + 1 } + word.text.count
                if current.count >= Self.maximumWords || letters > Self.maximumLetters || word.start - last.end > 0.6
                    || last.text.last.map({ ".?!।".contains($0) }) == true {
                    groups.append(current)
                    current = []
                }
            }
            current.append(word)
        }
        if !current.isEmpty { groups.append(current) }
        lines = groups.enumerated().map { i, group in
            let next = i + 1 < groups.count ? groups[i + 1][0].start : .infinity
            // Stays a moment after the last word, but never into the next line.
            return Line(words: group, start: group[0].start, end: min(next, group[group.count - 1].end + 0.8))
        }
    }

    /// The line on screen at `time` and which of its words is being said.
    public func line(at time: TimeInterval) -> (index: Int, current: Int)? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0, time < lines[low - 1].end else { return nil }
        let current = lines[low - 1].words.lastIndex { $0.start <= time } ?? 0
        return (low - 1, current)
    }
}

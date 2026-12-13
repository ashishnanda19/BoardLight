import Foundation
import Library
import Sections

/// What a section's notes are written from.
public struct SectionText: Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var words: [TranscriptWord]

    public init(start: TimeInterval, end: TimeInterval, words: [TranscriptWord]) {
        self.start = start
        self.end = end
        self.words = words
    }
}

public struct WrittenSection: Equatable, Sendable, Codable {
    public var heading: String
    public var keyPoints: [String]

    public init(heading: String, keyPoints: [String]) {
        self.heading = heading
        self.keyPoints = keyPoints
    }
}

/// Writes a heading and key points for each section (SPEC 4.3).
public protocol NotesProvider: Sendable {
    var mode: NotesMode { get }
    /// Returns exactly one entry per section.
    func write(_ sections: [SectionText], title: String, script: CaptionScript) async throws -> [WrittenSection]
}

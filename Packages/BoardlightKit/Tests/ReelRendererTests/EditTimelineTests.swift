import EventLog
import Library
import XCTest
@testable import ReelRenderer

private func word(_ text: String, _ start: Double, _ end: Double, filler: Bool = false) -> TranscriptWord {
    TranscriptWord(text: text, start: start, end: end, isFiller: filler)
}

final class EditTimelineTests: XCTestCase {
    func testNothingToCutKeepsTheWholeRange() {
        let timeline = EditTimeline.make(range: 0...10, words: [word("a", 1, 2)], pauses: [], strokes: [], options: .init())
        XCTAssertEqual(timeline.segments, [EditSegment(start: 0, end: 10)])
    }

    func testCutsFillersAndLongPausesLeavingABreath() {
        let timeline = EditTimeline.make(range: 0...20, words: [word("so", 2, 2.5, filler: true), word("array", 3, 4)],
                                         pauses: [TranscriptPause(start: 10, duration: 4)], strokes: [], options: .init())
        XCTAssertEqual(timeline.segments, [EditSegment(start: 0, end: 2), EditSegment(start: 2.5, end: 10.15),
                                           EditSegment(start: 13.85, end: 20)])
        XCTAssertEqual(timeline.duration, 20 - 0.5 - 3.7, accuracy: 0.001)
    }

    func testCuttingCanBeTurnedOff() {
        let timeline = EditTimeline.make(range: 0...20, words: [word("so", 2, 2.5, filler: true)],
                                         pauses: [TranscriptPause(start: 10, duration: 4)], strokes: [], options: .init(cutFillers: false))
        XCTAssertEqual(timeline.duration, 20)
    }

    func testSpeedsUpLongSilentWritingInsteadOfCuttingIt() {
        // Speech until 5 s and from 25 s; the pen is busy from 8 s to 20 s.
        let strokes = stride(from: 8.0, to: 20, by: 2).map { Stroke(start: $0, end: $0 + 1.5) }
        let timeline = EditTimeline.make(range: 0...30, words: [word("a", 4, 5), word("b", 25, 26)],
                                         pauses: [TranscriptPause(start: 5, duration: 20)], strokes: strokes,
                                         options: .init(silentWritingSpeed: 2))
        // The writing is sped up, not cut; the dead air either side of it goes, except for a breath.
        XCTAssertEqual(timeline.segments, [EditSegment(start: 0, end: 5.15), EditSegment(start: 7.85, end: 8),
                                           EditSegment(start: 8, end: 19.5, speed: 2), EditSegment(start: 19.5, end: 19.65),
                                           EditSegment(start: 24.85, end: 30)])
    }

    func testAStrokeKeepsOnlyItsOwnPartOfAPause() {
        let timeline = EditTimeline.make(range: 0...20, words: [], pauses: [TranscriptPause(start: 5, duration: 10)],
                                         strokes: [Stroke(start: 6, end: 8)], options: .init())
        XCTAssertEqual(timeline.segments.map(\.start), [0, 5.85, 14.85])
        XCTAssertEqual(timeline.segments.map(\.end), [5.15, 8.15, 20])
    }

    func testShortSilentWritingStaysAtNormalSpeed() {
        let timeline = EditTimeline.make(range: 0...30, words: [word("a", 4, 5), word("b", 12, 13)], pauses: [],
                                         strokes: [Stroke(start: 6, end: 11)], options: .init(silentWritingSpeed: 2))
        XCTAssertEqual(timeline.segments, [EditSegment(start: 0, end: 30)])
    }

    func testTimesMapBothWaysAndCutWordsDisappear() {
        let timeline = EditTimeline(segments: [EditSegment(start: 10, end: 20), EditSegment(start: 30, end: 40, speed: 2)])
        XCTAssertEqual(timeline.duration, 15)
        XCTAssertEqual(timeline.sourceTime(at: 0), 10)
        XCTAssertEqual(timeline.sourceTime(at: 12), 34)
        XCTAssertEqual(timeline.outputTime(of: 34), 12)
        XCTAssertEqual(timeline.outputTime(of: 25), 10, "a cut moment lands where the edit resumes")
        XCTAssertEqual(timeline.words([word("kept", 11, 12), word("cut", 24, 25), word("later", 32, 34)]),
                       [word("kept", 1, 2), word("later", 11, 12)])
    }
}

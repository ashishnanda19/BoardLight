import EventLog
import Library
import XCTest
@testable import ReelRenderer

/// A stroke from one point to another, sampled 20 times a second.
private func stroke(_ start: Double, _ end: Double, from: (Double, Double), to: (Double, Double)) -> [InputEvent] {
    let steps = max(1, Int((end - start) * 20))
    var events = [InputEvent(t: start, type: .down, x: from.0, y: from.1)]
    for i in 1..<steps {
        let p = Double(i) / Double(steps)
        events.append(InputEvent(t: start + p * (end - start), type: .move, x: from.0 + (to.0 - from.0) * p, y: from.1 + (to.1 - from.1) * p))
    }
    events.append(InputEvent(t: end, type: .up, x: to.0, y: to.1))
    return events
}

private func strokes(_ events: [InputEvent]) -> [Stroke] {
    EventLogDocument(capture: .init(width: 1, height: 1), events: events).strokes
}

final class CameraPathTests: XCTestCase {
    func testZoomsInOnWritingAndOutAfterFourIdleSeconds() {
        let events = stroke(5, 8, from: (0.2, 0.2), to: (0.35, 0.25))
        let path = CameraPath.zoomingOnWriting(events: events, strokes: strokes(events))
        XCTAssertEqual(path.view(at: 2).width, 1)
        let zoomed = path.view(at: 7)
        XCTAssertTrue((1.6...2.2).contains(1 / zoomed.width), "\(zoomed)")
        XCTAssertTrue(zoomed.rect.contains(CGPoint(x: 0.28, y: 0.22)))
        XCTAssertEqual(path.view(at: 11).width, zoomed.width, "holds while the pen rests briefly")
        XCTAssertEqual(path.view(at: 13).width, 1)
    }

    func testAClickDoesNotZoom() {
        let events = stroke(5, 5.1, from: (0.5, 0.5), to: (0.5, 0.5))
        XCTAssertEqual(CameraPath.zoomingOnWriting(events: events, strokes: strokes(events)).moves, [])
    }

    func testNeverChangesTheZoomTwiceWithinTwoSeconds() {
        // Writing that hops between far corners in quick succession.
        var events: [InputEvent] = []
        for i in 0..<12 {
            let x = i % 2 == 0 ? 0.1 : 0.8
            events += stroke(1 + Double(i) * 1.3, 2.1 + Double(i) * 1.3, from: (x, 0.2), to: (x + 0.05, 0.25))
        }
        let moves = CameraPath.zoomingOnWriting(events: events, strokes: strokes(events)).moves
        XCTAssertFalse(moves.isEmpty)
        for (a, b) in zip(moves, moves.dropFirst()) { XCTAssertGreaterThanOrEqual(b.time - a.time, 2) }
    }

    func testTheReelWindowHoldsStillWhileThePenJitters() {
        var events: [InputEvent] = []
        for i in 0..<10 { events += stroke(Double(i), Double(i) + 0.6, from: (0.48, 0.4), to: (0.53, 0.42)) }
        let path = CameraPath.following(events: events, strokes: strokes(events), range: 0...10, aspect: 1.6)
        XCTAssertEqual(path.moves, [])
        XCTAssertEqual(path.view(at: 3).width, 9.0 / 16 / 1.6, accuracy: 0.001)
        XCTAssertEqual(path.view(at: 3).height, 1)
    }

    func testTheReelWindowFollowsSmoothlyAndNotTooOften() {
        var events: [InputEvent] = []
        for i in 0..<20 {
            let x = i % 2 == 0 ? 0.1 : 0.85
            events += stroke(Double(i) * 0.8, Double(i) * 0.8 + 0.5, from: (x, 0.5), to: (x, 0.52))
        }
        let path = CameraPath.following(events: events, strokes: strokes(events), range: 0...16, aspect: 1.6)
        XCTAssertFalse(path.moves.isEmpty)
        for (a, b) in zip(path.moves, path.moves.dropFirst()) { XCTAssertGreaterThanOrEqual(b.time - a.time, 1.5) }
        var previous = path.view(at: 0).x
        for frame in 1...480 {
            let view = path.view(at: Double(frame) / 30)
            XCTAssertLessThan(abs(view.x - previous), 0.08, "a jump at \(Double(frame) / 30)")
            XCTAssertTrue(view.rect.minX >= -0.0001 && view.rect.maxX <= 1.0001, "\(view)")
            previous = view.x
        }
    }

    func testAStrayClickDoesNotPullTheReelWindowAway() {
        var events = stroke(1, 4, from: (0.15, 0.4), to: (0.25, 0.42))
        events += stroke(6, 6.1, from: (0.95, 0.05), to: (0.95, 0.05)) // a toolbar button
        events += stroke(9, 12, from: (0.15, 0.5), to: (0.25, 0.52))
        let path = CameraPath.following(events: events, strokes: strokes(events), range: 0...13, aspect: 1.6)
        XCTAssertEqual(path.moves, [])
        XCTAssertEqual(path.view(at: 7).width, 9.0 / 16 / 1.6, accuracy: 0.001)
    }

    func testAReelWithNoPenDataShowsTheWholePicture() {
        let path = CameraPath.following(events: [], strokes: [], range: 0...10, aspect: 1.6)
        XCTAssertEqual(path, .whole)
    }

    func testAWideLineWidensTheReelWindow() {
        let events = stroke(1, 4, from: (0.2, 0.5), to: (0.7, 0.5))
        let path = CameraPath.following(events: events, strokes: strokes(events), range: 0...5, aspect: 1.6)
        XCTAssertEqual(path.view(at: 2).width, 0.58, accuracy: 0.01)
    }
}

final class PointerPathTests: XCTestCase {
    func testHidesAPointerThatRests() {
        let events = (0..<40).map { InputEvent(t: Double($0) * 0.05, type: .move, x: 0.2 + Double($0) * 0.01, y: 0.5) }
        let pointer = PointerPath(events: events)
        XCTAssertEqual(try XCTUnwrap(pointer.position(at: 1)).x, 0.4, accuracy: 0.02)
        XCTAssertNil(pointer.position(at: 5))
        XCTAssertNil(PointerPath(events: []).position(at: 1))
    }

    func testAHeldPenStaysVisible() {
        let events = [InputEvent(t: 1, type: .down, x: 0.5, y: 0.5), InputEvent(t: 9, type: .up, x: 0.5, y: 0.5)]
        XCTAssertNotNil(PointerPath(events: events).position(at: 6))
    }
}

final class CaptionTrackTests: XCTestCase {
    private func words(_ text: String, from start: Double) -> [TranscriptWord] {
        text.split(separator: " ").enumerated().map {
            TranscriptWord(text: String($0.element), start: start + Double($0.offset) * 0.5, end: start + Double($0.offset) * 0.5 + 0.4)
        }
    }

    func testBreaksLinesAtFourWordsPausesAndFullStops() {
        let track = CaptionTrack(words: words("ek do teen char paanch.", from: 0) + words("naya sentence", from: 2.5) + words("later", from: 8))
        XCTAssertEqual(track.lines.map { $0.words.map(\.text).joined(separator: " ") },
                       ["ek do teen char", "paanch.", "naya sentence", "later"])
    }

    func testHighlightsTheWordBeingSaidAndClearsAfterwards() throws {
        let track = CaptionTrack(words: words("ek do teen", from: 1))
        XCTAssertNil(track.line(at: 0.5))
        XCTAssertEqual(try XCTUnwrap(track.line(at: 1.1)).current, 0)
        XCTAssertEqual(try XCTUnwrap(track.line(at: 1.6)).current, 1)
        XCTAssertEqual(try XCTUnwrap(track.line(at: 2.45)).current, 2, "stays up between and just after words")
        XCTAssertNil(track.line(at: 4))
    }
}

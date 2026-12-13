import XCTest
@testable import EventLog

final class EventLogTests: XCTestCase {
    func testTimelineRemovesPauses() {
        var timeline = RecordingTimeline()
        XCTAssertNil(timeline.videoTime(atHost: 100))
        timeline.start(at: 100)
        timeline.pause(at: 110)
        XCTAssertTrue(timeline.isPaused)
        XCTAssertEqual(timeline.duration(atHost: 150), 10)
        timeline.resume(at: 160)
        timeline.stop(at: 165)

        XCTAssertNil(timeline.videoTime(atHost: 99), "before the start")
        XCTAssertEqual(timeline.videoTime(atHost: 105), 5)
        XCTAssertNil(timeline.videoTime(atHost: 130), "during the pause")
        XCTAssertEqual(timeline.videoTime(atHost: 162), 12)
        XCTAssertNil(timeline.videoTime(atHost: 170), "after the stop")
        XCTAssertEqual(timeline.duration(atHost: 500), 15)
    }

    func testEventsAreRelativeToTheCapturedAreaAndSkipPauses() {
        var timeline = RecordingTimeline()
        timeline.start(at: 10)
        timeline.pause(at: 20)
        timeline.resume(at: 30)

        let collector = EventCollector(area: CGRect(x: 100, y: 50, width: 800, height: 400))
        collector.add(RawInput(kind: .down, hostTime: 12, location: CGPoint(x: 500, y: 250), isPen: true, pressure: 0.5, button: .left))
        collector.add(RawInput(kind: .up, hostTime: 25, location: CGPoint(x: 500, y: 250), button: .left))   // paused
        collector.add(RawInput(kind: .scroll, hostTime: 31, location: CGPoint(x: 100, y: 50)))

        XCTAssertEqual(collector.events(on: timeline), [
            InputEvent(t: 2, type: .down, x: 0.5, y: 0.5, source: .pen, pressure: 0.5, button: .left),
            InputEvent(t: 11, type: .scroll, x: 0, y: 0, source: .mouse),
        ])
    }

    func testPointerMovesAreLimitedToSixtyASecond() {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        let collector = EventCollector(area: CGRect(x: 0, y: 0, width: 100, height: 100))
        for i in 0..<200 {
            collector.add(RawInput(kind: .move, hostTime: Double(i) * 0.005, location: CGPoint(x: 1, y: 1)))
        }
        XCTAssertLessThanOrEqual(collector.events(on: timeline).count, 61)
        XCTAssertGreaterThan(collector.events(on: timeline).count, 40)
    }

    func testAKeyPressRecordsOnlyItsTime() throws {
        var timeline = RecordingTimeline()
        timeline.start(at: 0)
        let collector = EventCollector(area: CGRect(x: 0, y: 0, width: 100, height: 100))
        collector.add(RawInput(kind: .key, hostTime: 1.5, location: CGPoint(x: 40, y: 40)))
        let data = try JSONEncoder().encode(collector.events(on: timeline))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(Set(object[0].keys), ["t", "type"])
    }

    func testDocumentRoundTripsWithItsVersion() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let document = EventLogDocument(capture: .init(width: 1920, height: 1080),
                                        events: [InputEvent(t: 1, type: .move, x: 0.1, y: 0.2, source: .mouse)])
        try document.write(to: url)
        XCTAssertEqual(try EventLogDocument.read(from: url), document)
        XCTAssertEqual(document.version, 1)
    }
}

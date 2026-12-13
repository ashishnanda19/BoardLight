import AVFoundation
import EventLog
import XCTest
@testable import Snapshots

/// A white board that "handwriting" is added to.
private struct Board {
    static let width = 320, height = 180
    var pixels = [UInt8](repeating: 240, count: width * height)

    mutating func write(_ x: Int, _ y: Int, _ w: Int = 40, _ h: Int = 6) {
        for row in y..<y + h { for column in x..<x + w { pixels[row * Self.width + column] = 20 } }
    }
    mutating func wipe() { pixels = [UInt8](repeating: 240, count: Self.width * Self.height) }
    var frame: GrayFrame { GrayFrame(width: Self.width, height: Self.height, pixels: pixels) }
}

final class SnapshotDetectorTests: XCTestCase {
    /// Runs the detector over `seconds`, letting `draw` change the board at each tick.
    private func picks(seconds: Double, strokes: [Stroke] = [], ignored: [Bool]? = nil,
                       draw: (inout Board, Double) -> Void) -> [Double] {
        var detector = SnapshotDetector(strokes: strokes, ignored: ignored)
        var board = Board()
        for i in 0..<Int(seconds / SnapshotDetector.tick) {
            draw(&board, Double(i) * SnapshotDetector.tick)
            detector.add(board.frame)
        }
        return detector.finish().map(\.time)
    }

    func testTakesOneSnapshotThreeSecondsAfterWritingStops() {
        let times = picks(seconds: 20) { board, t in
            if t >= 1, t <= 5 { board.write(Int(t * 40), 20) }
        }
        XCTAssertEqual(times, [8.0])
    }

    func testAnUntouchedScreenGivesNothing() {
        XCTAssertEqual(picks(seconds: 30) { _, _ in }, [])
    }

    func testWaitsWhileThePenIsStillDown() {
        // The picture stopped changing at 2 s, but the pen is in use until 9 s.
        let times = picks(seconds: 20, strokes: [Stroke(start: 1, end: 9)]) { board, t in
            if t == 2 { board.write(50, 50) }
        }
        XCTAssertEqual(times, [12.5])
    }

    func testKeepsABoardThatIsWipedBeforeItRests() {
        let times = picks(seconds: 30) { board, t in
            if t >= 1, t < 6 { board.write(Int(t * 40), 30) }
            if t == 6.5 { board.wipe(); board.write(0, 90, 320, 90) } // a new slide straight away
        }
        XCTAssertEqual(times.first, 6.0)
        XCTAssertEqual(times.count, 2)
    }

    func testAMovingCursorIsNotWriting() {
        let times = picks(seconds: 30) { board, t in
            board.wipe()
            board.write(Int(t * 8) % 280, 100, 4, 6)
        }
        XCTAssertEqual(times, [])
    }

    func testAnAlmostIdenticalBoardIsNotKeptTwice() {
        let times = picks(seconds: 40) { board, t in
            if t == 1 { board.write(20, 20, 200, 20) }
            if t == 12 { board.write(20, 60, 12, 16) } // a tick mark
        }
        XCTAssertEqual(times.count, 1, "\(times)")
    }

    func testABoardBuiltAgainLaterIsNotKeptTwice() {
        // Written in small steps, replaced by another board, then written out again the same way.
        let times = picks(seconds: 34) { board, t in
            if t == 14 || t == 19 { board.wipe() }
            if t == 1 || t == 19 { board.write(20, 20, 200, 20) }
            if t == 5 || t == 23 { board.write(20, 60) }
            if t == 9 || t == 27 { board.write(120, 60) }
            if t == 14 { board.write(0, 100, 300, 20) }
        }
        XCTAssertEqual(times.count, 2, "the two boards, once each: \(times)")
    }

    func testAConstantlyMovingWebcamIsIgnored() {
        var mask = MotionMask()
        var frames: [GrayFrame] = []
        for i in 0..<80 {
            var board = Board()
            board.write(270 + i * 7 % 17, 140, 30, 30) // the bubble moves at every tick
            if i >= 4 { board.write(20, 20, 200, 20) }
            frames.append(board.frame)
            mask.add(board.frame)
        }
        let ignored = mask.ignored(width: Board.width, height: Board.height)
        XCTAssertNotNil(ignored)

        var plain = SnapshotDetector()
        var masked = SnapshotDetector(ignored: ignored)
        for frame in frames { plain.add(frame); masked.add(frame) }
        XCTAssertEqual(plain.finish().filter { $0.time < 30 }.count, 0, "the bubble stops the screen resting")
        XCTAssertEqual(masked.finish().map(\.time).first, 5.0)
        // The bubble alone is not writing, and does not stop a later board replacing an earlier one.
        // Between these two the bubble jumps far enough to look like lost writing.
        let early = SnapshotDetector.blanked(frames[12], ignored), late = SnapshotDetector.blanked(frames[13], ignored)
        XCTAssertTrue(SnapshotDetector.contains(late, early))
        XCTAssertFalse(SnapshotDetector.contains(frames[13], frames[12]), "without the mask the bubble hides it")
    }

    func testALaterBoardThatOnlyAddsContainsTheEarlierOne() {
        var earlier = Board()
        earlier.write(20, 20, 100, 20)
        var later = earlier
        later.write(20, 80, 100, 20)
        XCTAssertTrue(SnapshotDetector.contains(later.frame, earlier.frame))
        XCTAssertFalse(SnapshotDetector.contains(earlier.frame, later.frame))
    }

    func testStrokesComeFromDownMoveAndUp() {
        let log = EventLogDocument(capture: .init(width: 100, height: 100), events: [
            InputEvent(t: 1, type: .down), InputEvent(t: 1.5, type: .move), InputEvent(t: 2, type: .up),
            InputEvent(t: 3, type: .move), InputEvent(t: 4, type: .key), InputEvent(t: 5, type: .down),
            InputEvent(t: 6, type: .move),
        ])
        XCTAssertEqual(BoardSnapshots.strokes(in: log), [Stroke(start: 1, end: 2), Stroke(start: 5, end: 6)])
    }
}

/// Writes a small movie with a frame only when the board changes, as screen recording does.
func writeBoardMovie(to url: URL, seconds: Double, changes: [(Double, [(x: Int, y: Int, w: Int, h: Int)], wipe: Bool)]) async throws {
    let width = 640, height = 360
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)

    var marks: [(x: Int, y: Int, w: Int, h: Int)] = []
    func append(_ time: Double) async throws {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(CGColor(gray: 0.97, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.08, alpha: 1))
        for mark in marks { context.fill(CGRect(x: mark.x, y: height - mark.y - mark.h, width: mark.w, height: mark.h)) }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        XCTAssertTrue(adaptor.append(buffer!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
    }

    try await append(0)
    for change in changes {
        if change.wipe { marks = [] }
        marks += change.1
        try await append(change.0)
    }
    try await append(seconds)
    input.markAsFinished()
    await writer.finishWriting()
    XCTAssertEqual(writer.status, .completed)
}

final class BoardSnapshotMovieTests: XCTestCase {
    func testExtractsOnePicturePerBoard() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appending(path: "original.mov")
        var changes: [(Double, [(x: Int, y: Int, w: Int, h: Int)], wipe: Bool)] = []
        for i in 0..<6 { changes.append((1 + Double(i) * 0.5, [(40 + i * 60, 40, 50, 14)], false)) }
        changes.append((12, [(40, 200, 400, 30)], true))
        try await writeBoardMovie(to: movie, seconds: 20, changes: changes)

        let found = try await BoardSnapshots.extract(movie: movie, strokes: [], folder: folder, subfolder: "snapshots") { _ in }
        XCTAssertEqual(found.map(\.time), [6.5, 15.0], "3 s after each board stopped changing")
        XCTAssertFalse(SnapshotDetector.contains(found[1].frame, found[0].frame), "each keeps its own picture")
        for snapshot in found {
            let size = try folder.appending(path: snapshot.file).resourceValues(forKeys: [.fileSizeKey]).fileSize
            XCTAssertGreaterThan(size ?? 0, 1000)
        }
    }

    func testSeesAChangeThatLandsBetweenTicksBeforeAStillScreen() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appending(path: "original.mov")
        try await writeBoardMovie(to: movie, seconds: 12, changes: [(1.1, [(40, 40, 400, 30)], false)])
        let found = try await BoardSnapshots.extract(movie: movie, strokes: [], folder: folder, subfolder: "snapshots") { _ in }
        XCTAssertEqual(found.map(\.time), [4.5])
    }
}

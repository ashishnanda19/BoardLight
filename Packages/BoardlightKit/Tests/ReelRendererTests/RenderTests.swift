import AVFoundation
import EventLog
import Library
import XCTest
@testable import ReelRenderer

/// A 1280×800 movie with a frame only at 0, 4 and 10 seconds, as a still screen records.
private func writeStillMovie(to url: URL) async throws {
    let width = 1280, height = 800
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
    for time in [0.0, 4, 10] {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(CGColor(gray: 0.95, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Stripes, so any pan or zoom changes the picture.
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for x in stride(from: 0, to: width, by: 90) { context.fill(CGRect(x: x, y: 300, width: 20 + x / 40, height: 260)) }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        XCTAssertTrue(adaptor.append(buffer!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
    }
    input.markAsFinished()
    await writer.finishWriting()
}

private func pixels(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    data.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return data
}

/// How many pixels are close to the yellow behind the spoken word.
private func yellow(_ image: CGImage) -> Int {
    let data = pixels(image)
    return stride(from: 0, to: data.count, by: 4).filter { data[$0] > 235 && (180...220).contains(data[$0 + 1]) && data[$0 + 2] < 100 }.count
}

private func difference(_ a: CGImage, _ b: CGImage) -> Double {
    let x = pixels(a), y = pixels(b)
    guard x.count == y.count else { return 1 }
    return Double(x.indices.filter { abs(Int(x[$0]) - Int(y[$0])) > 40 }.count) / Double(x.count)
}

final class RenderTests: XCTestCase {
    private var folder: URL!
    private var movie: URL { folder.appending(path: "original.mov") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await writeStillMovie(to: movie)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func plan() -> RenderPlan {
        let timeline = EditTimeline(segments: [EditSegment(start: 0, end: 3), EditSegment(start: 5, end: 9, speed: 2)])
        let camera = CameraPath(start: .at(0.2, 0.5, width: 0.35, height: 1),
                                moves: [.init(time: 1, view: .at(0.8, 0.5, width: 0.35, height: 1))])
        let captions = CaptionTrack(words: [TranscriptWord(text: "bubble", start: 2.5, end: 3), TranscriptWord(text: "sort", start: 3, end: 3.5)])
        return RenderPlan(timeline: timeline, size: RenderPlan.reelSize, camera: camera, captions: captions, title: "Bubble Sort")
    }

    func testExportsAnUprightVideoWithTheCutsAndSpeedUp() async throws {
        let target = folder.appending(path: "reel.mp4")
        try await VideoRenderer.export(movie: movie, plan: plan(), to: target)
        let asset = AVURLAsset(url: target)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 5, accuracy: 0.1, "3 s, then 4 s at double speed")
        let track = try await asset.loadTracks(withMediaType: .video).first
        let size = try await XCTUnwrap(track).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["original.mov", "reel.mp4"])

        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        func frame(_ time: Double) async throws -> CGImage {
            try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        }
        // The recording holds one frame from 0 to 4 s, yet the camera pans at 1 s.
        let before = try await frame(0.9), during = try await frame(1.3), after = try await frame(2.2)
        XCTAssertGreaterThan(difference(before, during), 0.02)
        XCTAssertGreaterThan(difference(during, after), 0.02)
        XCTAssertLessThan(yellow(after), 200, "no caption or title card yet")
        let speaking = try await frame(2.7)
        XCTAssertGreaterThan(yellow(speaking), 3000, "the word being said is highlighted")
    }

    @MainActor func testThePreviewIsPlayable() async throws {
        let item = try await VideoRenderer.playerItem(movie: movie, plan: plan())
        let player = AVPlayer(playerItem: item)
        for _ in 0..<200 where item.status == .unknown { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(item.status, .readyToPlay, "\(String(describing: item.error))")
        player.play()
        for _ in 0..<200 where player.currentTime().seconds < 0.5 { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertGreaterThanOrEqual(player.currentTime().seconds, 0.5)
    }

    func testTheStillShowsTheTitleCard() async throws {
        let image = try await VideoRenderer.still(movie: movie, plan: plan(), at: 0.5)
        XCTAssertEqual(image.width, 1080)
        XCTAssertGreaterThan(yellow(image), 10_000)
    }

    func testAClearedTitleDrawsNoCard() async throws {
        var blank = plan()
        blank.title = "  "
        let image = try await VideoRenderer.still(movie: movie, plan: blank, at: 0.5)
        XCTAssertLessThan(yellow(image), 200)
    }

    func testAPlanWithEverythingCutSaysSo() async throws {
        do {
            _ = try await VideoRenderer.prepare(movie: movie, plan: RenderPlan(timeline: EditTimeline(segments: [])))
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is RenderError, "\(error)")
        }
    }
}

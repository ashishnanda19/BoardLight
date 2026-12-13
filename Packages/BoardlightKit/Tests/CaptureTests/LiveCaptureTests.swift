import AppKit
import AVFoundation
import XCTest
@testable import Capture

/// Records a window this test creates, so nothing else on the screen is captured.
/// Needs Screen Recording permission, so it only runs when asked:
///     BOARDLIGHT_LIVE_CAPTURE=1 swift test --filter LiveCaptureTests
/// Add BOARDLIGHT_LIVE_MIC=1 to include the microphone (the file is deleted afterwards).
final class LiveCaptureTests: XCTestCase {
    @MainActor
    func testRecordingAWindowWithAPause() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["BOARDLIGHT_LIVE_CAPTURE"] == "1", "set BOARDLIGHT_LIVE_CAPTURE=1 to run")

        NSApplication.shared.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 640, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Boardlight capture test"
        window.isReleasedWhenClosed = false
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.systemRed.cgColor
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.close() }

        let folder = FileManager.default.temporaryDirectory.appending(path: "bl-live-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let microphone = environment["BOARDLIGHT_LIVE_MIC"] == "1" ? CaptureCatalog.defaultMicrophoneID : nil
        let request = RecordingRequest(sourceID: CaptureSourceInfo.windowID(CGWindowID(window.windowNumber)),
                                       microphoneID: microphone, folder: folder, excludedBundleID: nil)
        try await Task.sleep(for: .milliseconds(500))

        let engine = LiveRecordingEngine()
        try await engine.start(request)
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(engine.elapsed, 2, accuracy: 0.6)
        engine.pause()
        let pausedAt = engine.elapsed
        view.layer?.backgroundColor = NSColor.systemGreen.cgColor
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(engine.elapsed, pausedAt, accuracy: 0.05, "the clock stops while paused")
        engine.resume()
        // The window now stays still to the end.
        try await Task.sleep(for: .seconds(2))
        let result = try await engine.stop()

        let asset = AVURLAsset(url: request.movieURL)
        let total = try await asset.load(.duration).seconds
        XCTAssertEqual(result.duration, 4, accuracy: 0.6)
        XCTAssertEqual(total, result.duration, accuracy: 0.2)

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        let size = try await video.load(.naturalSize)
        XCTAssertGreaterThanOrEqual(size.width, 640)
        let videoRange = try await video.load(.timeRange)
        XCTAssertEqual(videoRange.duration.seconds, total, accuracy: 0.2)
        if microphone != nil {
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            let audio = try XCTUnwrap(audioTracks.first)
            let range = try await audio.load(.timeRange)
            XCTAssertEqual(range.duration.seconds, total, accuracy: 0.3, "voice and picture are the same length")
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for (second, isRed) in [(1.0, true), (total - 0.3, false)] {
            let image = try await generator.image(at: CMTime(seconds: second, preferredTimescale: 600)).image
            let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: image.width / 2, y: image.height / 2))
            XCTAssertEqual(color.redComponent > color.greenComponent, isRed, "wrong picture at \(second) s")
        }
        print("LIVE: \(String(format: "%.2f", total)) s, \(Int(size.width))x\(Int(size.height)), audio \(microphone != nil), input logged \(result.loggedInput)")
    }
}

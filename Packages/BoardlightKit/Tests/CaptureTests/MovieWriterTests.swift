import AVFoundation
import XCTest
@testable import Capture

final class MovieWriterTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    private func frame(_ shade: UInt8) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        memset(CVPixelBufferGetBaseAddress(buffer!), Int32(shade), CVPixelBufferGetDataSize(buffer!))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        return buffer!
    }

    /// 0.1 s of a 440 Hz tone as 16-bit mono PCM.
    private func tone() throws -> CMSampleBuffer {
        let count = 4_800
        let samples = (0..<count).map { Int16(8_000 * sin(Double($0) * 2 * .pi * 440 / 48_000)) }
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: count * 2,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        samples.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: count * 2) }
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: format!,
                                                            sampleCount: count, presentationTimeStamp: .zero,
                                                            packetDescriptions: nil, sampleBufferOut: &buffer)
        return try XCTUnwrap(buffer)
    }

    /// Feeds voice for `seconds`, and a new picture only in the first half (then the screen is still).
    private func record(_ writer: MovieWriter, from start: Double, seconds: Double) async throws {
        let sound = try tone()
        for step in 0..<Int(seconds * 10) {
            let t = start + Double(step) * 0.1
            if Double(step) * 0.1 < seconds / 2 { writer.appendVideo(frame(UInt8(step * 7 % 250)), hostTime: t) }
            writer.appendAudio(sound, hostTime: t)
            writer.keepAlive(hostTime: t)
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    func testPauseAndResumeMakeOneContinuousFile() async throws {
        let writer = try MovieWriter(url: url, width: 320, height: 180, includesAudio: true)
        try await record(writer, from: 1_000, seconds: 3)
        writer.pause(hostTime: 1_003)
        // Arrives during the pause: must not be in the file.
        try await record(writer, from: 1_004, seconds: 2)
        writer.resume(hostTime: 1_020)
        try await record(writer, from: 1_020, seconds: 2)
        let duration = try await writer.finish(hostTime: 1_022)

        XCTAssertEqual(duration, 5, accuracy: 0.01, "3 s before the pause and 2 s after it")
        let asset = AVURLAsset(url: url)
        let total = try await asset.load(.duration).seconds
        XCTAssertEqual(total, 5, accuracy: 0.15)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)
        for track in videoTracks + audioTracks {
            let range = try await track.load(.timeRange)
            XCTAssertEqual(range.duration.seconds, 5, accuracy: 0.15, "picture and voice end together")
        }
    }

    /// What a crash leaves behind must still play.
    func testAnUnfinishedFileIsReadableUpToTheLastFragment() async throws {
        let writer = try MovieWriter(url: url, width: 320, height: 180, includesAudio: true)
        let sound = try tone()
        for step in 0..<250 {
            writer.appendVideo(frame(UInt8(step % 250)), hostTime: 2_000 + Double(step) * 0.1)
            writer.appendAudio(sound, hostTime: 2_000 + Double(step) * 0.1)
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .seconds(1))
        // No finish(), as if the app had been killed: read a copy of what is on disk.
        let copy = url.deletingPathExtension().appendingPathExtension("copy.mov")
        try FileManager.default.copyItem(at: url, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let seconds = try await AVURLAsset(url: copy).load(.duration).seconds
        XCTAssertGreaterThanOrEqual(seconds, 9, "at least the first 10-second fragment survives")
        _ = try? await writer.finish(hostTime: 2_025)
    }

    func testNoPictureMeansNothingIsSaved() async throws {
        let writer = try MovieWriter(url: url, width: 320, height: 180, includesAudio: false)
        do {
            _ = try await writer.finish(hostTime: 5)
            XCTFail("expected an error")
        } catch {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }
}

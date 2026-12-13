import AVFoundation
import XCTest
@testable import Transcription

final class AudioSamplesTests: XCTestCase {
    /// Eleven minutes at the rate the app records: the length that used to come back as "no sound".
    func testReadsALongRecording() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "bl-audio-\(UUID()).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let seconds = 660.4
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            ])
            let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000))
            var left = Int(seconds * 48_000)
            while left > 0 {
                chunk.frameLength = AVAudioFrameCount(min(left, 48_000))
                for i in 0..<Int(chunk.frameLength) { chunk.floatChannelData![0][i] = 0.3 * sin(Float(i) * 0.05) }
                try file.write(from: chunk)
                left -= Int(chunk.frameLength)
            }
        }
        let samples = try await AudioSamples.load(url)
        XCTAssertEqual(Double(samples.count) / AudioSamples.rate, seconds, accuracy: 0.2)
        XCTAssertGreaterThan(samples.suffix(16_000).map(abs).max() ?? 0, 0.1, "sound right to the end")
    }
}

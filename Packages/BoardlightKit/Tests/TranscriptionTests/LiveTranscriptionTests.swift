import AVFoundation
import Library
import XCTest
@testable import Transcription

/// Runs the real models on speech made by a macOS voice. It shows that the pipeline works; it says
/// nothing about accuracy on real classes.
///
/// `say -v Lekha -o /tmp/x.aiff "..."`, then
/// `BOARDLIGHT_LIVE_ASR=/tmp/x.aiff swift test --filter LiveTranscriptionTests`
final class LiveTranscriptionTests: XCTestCase {
    /// Prints when each stage begins, so slow loading and slow decoding can be told apart.
    private final class StageClock: @unchecked Sendable {
        private let start = Date()
        private var last = ""
        private let lock = NSLock()
        func note(_ stage: TranscriptionStage) {
            let name = String(describing: stage).prefix { $0 != "(" }
            lock.withLock {
                guard name != last else { return }
                last = String(name)
                print("LIVE stage \(name) at \(String(format: "%.1f", -start.timeIntervalSinceNow)) s")
            }
        }
    }

    func testTranscribeAndTranslate() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_ASR"] else {
            throw XCTSkip("set BOARDLIGHT_LIVE_ASR to an audio file to run")
        }
        let url = URL(fileURLWithPath: path)
        let service = WhisperService()
        let model = "openai_whisper-large-v3-v20240930_626MB"
        var started = Date()
        let stages = StageClock()
        let transcript = try await service.transcribe(movie: url, model: model) { stages.note($0) }
        print("LIVE transcribe \(String(format: "%.1f", -started.timeIntervalSinceNow)) s")
        for script in [CaptionScript.hinglish, .hindi] {
            print("LIVE \(script.rawValue):", (transcript.words(script) ?? []).map { "\($0.text)\($0.isFiller ? "*" : "")" }.joined(separator: " "))
        }
        print("LIVE times:", (transcript.words(.hinglish) ?? []).map { String(format: "%.1f-%.1f", $0.start, $0.end) }.joined(separator: " "))
        print("LIVE pauses:", transcript.pauses)
        XCTAssertFalse(transcript.isEmpty)

        started = Date()
        let english = try await service.translate(movie: url) { _ in }
        print("LIVE english \(String(format: "%.1f", -started.timeIntervalSinceNow)) s:", english.map(\.text).joined(separator: " "))
        XCTAssertFalse(english.isEmpty)
    }

    /// Needs a long clip (a few minutes): cancels once decoding is under way.
    func testCancellingStopsDecoding() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_LONG"] else {
            throw XCTSkip("set BOARDLIGHT_LIVE_LONG to a long audio file to run")
        }
        let url = URL(fileURLWithPath: path)
        let service = WhisperService()
        let model = "openai_whisper-large-v3-v20240930_626MB"
        var started = Date()
        let transcript = try await service.transcribe(movie: url, model: model) { _ in }
        let full = -started.timeIntervalSinceNow
        print("LIVE long: \(String(format: "%.1f", full)) s for \(transcript.words(.hinglish)?.count ?? 0) words, \(transcript.pauses.count) pauses")

        started = Date()
        let (stages, decoding) = AsyncStream<Void>.makeStream()
        let task = Task {
            try await service.transcribe(movie: url, model: model) { stage in
                if case .transcribing = stage { decoding.yield() }
            }
        }
        for await _ in stages { break }
        try await Task.sleep(for: .seconds(1))
        let cancelledAt = Date()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("a cancelled transcription must not return a transcript")
        } catch is CancellationError {}
        print("LIVE cancel: stopped \(String(format: "%.1f", -cancelledAt.timeIntervalSinceNow)) s after asking")
    }
}

/// Writes transcript.json into a class folder (`BOARDLIGHT_LIVE_CLASS=<folder>`), for the notes check.
final class LiveClassTranscriptTests: XCTestCase {
    func testTranscribeAClassFolder() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_CLASS"] else { throw XCTSkip("set BOARDLIGHT_LIVE_CLASS") }
        let folder = URL(fileURLWithPath: path)
        let transcript = try await WhisperService().transcribe(
            movie: folder.appending(path: "original.mov"), model: "openai_whisper-large-v3-v20240930_626MB") { _ in }
        try transcript.write(to: folder)
    }
}

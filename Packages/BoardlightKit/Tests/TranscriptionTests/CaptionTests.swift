import Library
import XCTest
@testable import Transcription

final class CaptionScriptTests: XCTestCase {
    private func hinglish(_ sentence: String) -> String {
        sentence.split(separator: " ").map { CaptionScripts.hinglish(String($0)) }.joined(separator: " ")
    }

    func testHinglishReadsLikeItIsTyped() {
        XCTAssertEqual(hinglish("कल क्लास में हम रिकर्शन पढ़ेंगे।"), "kal class mein hum recursion padhenge.")
        XCTAssertEqual(hinglish("यह क्यों होता है?"), "yeh kyun hota hai?")
        XCTAssertEqual(hinglish("हाँ, तो बेस केस नहीं है"), "haan, toh base case nahi hai")
    }

    func testHindiKeepsDevanagariExceptTechnicalWords() {
        XCTAssertEqual(CaptionScripts.hindi("पढ़ेंगे"), "पढ़ेंगे")
        XCTAssertEqual(CaptionScripts.hindi("रिकर्शन,"), "recursion,")
        XCTAssertEqual(CaptionScripts.hindi("फ़ंक्शन"), "function", "composed and decomposed spellings match")
    }

    func testEnglishWordsPassThrough() {
        XCTAssertEqual(CaptionScripts.hinglish("Recursion."), "Recursion.")
        XCTAssertEqual(CaptionScripts.hindi("array"), "array")
    }
}

final class CutCandidateTests: XCTestCase {
    private func words(_ texts: [String]) -> [TranscriptWord] {
        texts.enumerated().map { TranscriptWord(text: $1, start: Double($0), end: Double($0) + 0.5) }
    }

    func testFillersInBothScriptsAreMarked() {
        let marked = CutCandidates.markFillers(words(["तो,", "basically", "stack", "you", "know", "Umm...", "मतलब"]))
        XCTAssertEqual(marked.map(\.isFiller), [true, true, false, true, true, true, true])
    }

    func testMatlabIsKeptWhenItMeansMeaning() {
        let marked = CutCandidates.markFillers(words(["ka", "matlab", "hai", "matlab", "ek", "इसका", "मतलब,", "मतलब", "ये"]))
        XCTAssertEqual(marked.map(\.isFiller), [false, false, false, true, false, false, false, true, false])
    }

    func testOnlyLongSilencesArePauses() {
        let rate = 16_000.0
        func tone(_ seconds: Double) -> [Float] { (0..<Int(seconds * rate)).map { 0.3 * sin(Float($0) * 0.2) } }
        func hush(_ seconds: Double) -> [Float] { [Float](repeating: 0.0005, count: Int(seconds * rate)) }
        let samples = tone(2) + hush(0.6) + tone(2) + hush(2.4) + tone(2)
        let pauses = CutCandidates.pauses(samples: samples, sampleRate: rate)
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.start ?? 0, 4.6, accuracy: 0.1)
        XCTAssertEqual(pauses.first?.duration ?? 0, 2.4, accuracy: 0.1)
    }
}

final class TranscriptTests: XCTestCase {
    private let transcript = Transcript(
        model: "test",
        words: [.hinglish: [
            TranscriptWord(text: "Toh", start: 0.0, end: 0.4, isFiller: true),
            TranscriptWord(text: "chalo.", start: 0.4, end: 1.0),
            TranscriptWord(text: "Recursion", start: 4.0, end: 4.8),
            TranscriptWord(text: "hai", start: 4.8, end: 5.2),
            TranscriptWord(text: "Bas.", start: 3_661.5, end: 3_662.0),
        ]],
        pauses: [TranscriptPause(start: 1.2, duration: 2.5)])

    func testSubtitleCuesBreakAtSentencesAndPauses() {
        XCTAssertEqual(transcript.srt(.hinglish), """
        1
        00:00:00,000 --> 00:00:01,000
        Toh chalo.

        2
        00:00:04,000 --> 00:00:05,200
        Recursion hai

        3
        01:01:01,500 --> 01:01:02,000
        Bas.

        """)
    }

    func testPanelShowsThePauseBetweenTheWords() throws {
        let tokens = transcript.paragraphs(.hinglish).flatMap(\.tokens)
        XCTAssertEqual(tokens.count, 6)
        guard case .pause(_, let start, let duration) = tokens[2] else { return XCTFail("expected a pause third") }
        XCTAssertEqual(start, 1.2)
        XCTAssertEqual(duration, 2.5)
        XCTAssertEqual(Set(tokens.map(\.id)).count, 6, "ids are unique")
        XCTAssertTrue(transcript.paragraphs(.english).isEmpty)
    }

    func testSavingsCountFillersAndPauses() {
        XCTAssertEqual(transcript.cutSavings, 0.4 + 2.2, accuracy: 0.001)
    }

    func testFileRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bl-tr-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try transcript.write(to: folder)
        XCTAssertEqual(Transcript.read(from: folder), transcript)
    }
}

final class ChunkingTests: XCTestCase {
    func testLongAudioIsSplitInTheQuietPartsWithNothingLost() {
        let rate = 16_000
        var samples: [Float] = []
        for _ in 0..<6 {
            samples += (0..<rate * 11).map { 0.3 * sin(Float($0) * 0.2) }
            samples += [Float](repeating: 0, count: rate)
        }
        let chunks = WhisperDecoding.chunks(samples, sampleRate: rate)
        XCTAssertEqual(chunks.first?.lowerBound, 0)
        XCTAssertEqual(chunks.last?.upperBound, samples.count)
        for (a, b) in zip(chunks, chunks.dropFirst()) {
            XCTAssertEqual(a.upperBound, b.lowerBound)
            XCTAssertEqual(samples[b.lowerBound], 0, "cut inside a silence")
        }
        XCTAssertTrue(chunks.allSatisfy { Double($0.count) / Double(rate) <= WhisperDecoding.longestChunk })
    }

    func testShortAudioIsOneChunk() {
        XCTAssertEqual(WhisperDecoding.chunks([Float](repeating: 0, count: 16_000), sampleRate: 16_000), [0..<16_000])
        XCTAssertTrue(WhisperDecoding.chunks([], sampleRate: 16_000).isEmpty)
    }
}

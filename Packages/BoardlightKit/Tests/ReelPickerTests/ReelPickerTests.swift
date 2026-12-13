import EventLog
import Library
import XCTest
import ReelRenderer
@testable import ReelPicker

/// Sentences of ten words, four seconds each, a second apart.
private func talk(_ count: Int, _ text: (Int) -> String = { _ in "array element compare swap sorted list index value pass loop." }) -> [TranscriptWord] {
    (0..<count).flatMap { i in
        text(i).split(separator: " ").enumerated().map { j, word in
            let start = Double(i) * 5 + Double(j) * 0.4
            return TranscriptWord(text: String(word), start: start, end: start + 0.4)
        }
    }
}

final class ReelChooserTests: XCTestCase {
    func testSplitsSentencesAtPunctuationAndSilence() {
        XCTAssertEqual(Sentence.split(talk(3)).count, 3)
        let run = [TranscriptWord(text: "ek", start: 0, end: 0.5), TranscriptWord(text: "do", start: 2, end: 2.5)]
        XCTAssertEqual(Sentence.split(run).map(\.text), ["ek", "do"])
    }

    func testPicksThreeToFiveClipsOfTwentyToSixtySecondsOnSentenceBoundaries() {
        let sentences = Sentence.split(talk(80))
        let choices = ReelChooser.pick(sentences, strokes: [], count: ReelChooser.wanted(forDuration: 400))
        XCTAssertTrue((3...5).contains(choices.count), "\(choices)")
        for choice in choices {
            XCTAssertTrue(ReelChooser.length.contains(sentences[choice.last].end - sentences[choice.first].start))
        }
        for (a, b) in zip(choices, choices.dropFirst()) { XCTAssertLessThan(a.last, b.first, "no overlap") }
    }

    func testPrefersTheTrickAndTheWriting() {
        let sentences = Sentence.split(talk(40) { $0 == 20 ? "yaad rakhna yeh trick exam mein bahut kaam aati hai." : "array element compare swap sorted list index value pass loop." })
        let choice = ReelChooser.pick(sentences, strokes: [], count: 1)
        XCTAssertTrue((choice[0].first...choice[0].last).contains(20), "\(choice)")

        let plain = Sentence.split(talk(40))
        let written = ReelChooser.pick(plain, strokes: [Stroke(start: 120, end: 150)], count: 1)
        XCTAssertGreaterThan(plain[written[0].last].end, 120)
        XCTAssertLessThan(plain[written[0].first].start, 150)
    }

    func testAShortClassStillGivesThreeAndSkipsWhatIsTaken() {
        let sentences = Sentence.split(talk(17)) // 85 seconds
        let choices = ReelChooser.pick(sentences, strokes: [], count: 3)
        XCTAssertEqual(choices.count, 3, "\(choices)")
        XCTAssertEqual(ReelChooser.pick(sentences, strokes: [], count: 3, avoiding: [0...85]), [])
        XCTAssertEqual(ReelChooser.wanted(forDuration: 45), 0)
    }

    func testThrowsOutAServersBadAnswers() {
        let sentences = Sentence.split(talk(40))
        let answers = [Choice(first: 0, last: 5), Choice(first: 3, last: 9), Choice(first: 10, last: 11), Choice(first: 30, last: 99),
                       Choice(first: 12, last: 17)]
        XCTAssertEqual(ServerReelPicker.usable(answers, in: sentences, count: 5, avoiding: []),
                       [Choice(first: 0, last: 5), Choice(first: 12, last: 17)])
    }
}

/// Picks reels for a class folder that has a transcript and exports the first one and the edited
/// class into it (`BOARDLIGHT_LIVE_CLASS=<folder>`).
final class LiveReelTests: XCTestCase {
    func testMakeReelsForAClassFolder() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_CLASS"] else { throw XCTSkip("set BOARDLIGHT_LIVE_CLASS") }
        let folder = URL(fileURLWithPath: path)
        let meta = try XCTUnwrap(LectureFolders.meta(in: folder))
        let transcript = try XCTUnwrap(Transcript.read(from: folder))
        var started = Date()
        let reels = try await ReelMaker().pickReels(folder: folder, meta: meta, transcript: transcript) { _ in }
        print("LIVE reels picked in \(Date().timeIntervalSince(started)) s:",
              reels.clips.map { "\($0.title) [\(Int($0.start))-\(Int($0.end)), \(Int($0.duration)) s, \($0.picture == nil ? "no still" : "still")]" })

        let material = ClassMaterial(folder: folder, meta: meta)
        let clip = try XCTUnwrap(reels.clips.first)
        started = Date()
        try await VideoRenderer.export(movie: material.movie,
                                       plan: material.reel(clip.start...clip.end, title: clip.title, script: .hinglish),
                                       to: folder.appending(path: "reels/live.mp4"))
        print("LIVE reel exported in \(Date().timeIntervalSince(started)) s")
        started = Date()
        let full = material.full(.init(cutFillers: true, speed: 2, burnInCaptions: true, script: .hinglish))
        try await VideoRenderer.export(movie: material.movie, plan: full, to: folder.appending(path: "live-full.mp4"))
        print("LIVE full: \(meta.duration) s -> \(full.timeline.duration) s, exported in \(Date().timeIntervalSince(started)) s")
    }
}

/// Against a running server and a signed-in session (see LiveServerNotesTests).
final class LiveServerReelTests: XCTestCase {
    func testTheAppAndServerAgreeOnTheFormat() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["BOARDLIGHT_NOTES_SERVER"].flatMap(URL.init(string:)),
              let session = environment["BOARDLIGHT_SESSION"] else {
            throw XCTSkip("set BOARDLIGHT_NOTES_SERVER and BOARDLIGHT_SESSION")
        }
        let sentences = Sentence.split(talk(12))
        let choices = try await ServerReelPicker(access: ServerAccess(url: url, session: session), lecture: UUID()).choose(sentences, title: "DSA", script: .hinglish, count: 3)
        XCTAssertEqual(choices, [Choice(first: 0, last: 11, title: "Base case")])
    }
}

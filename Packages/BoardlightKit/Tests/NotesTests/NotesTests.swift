import AVFoundation
import Library
import PDFKit
import Sections
import XCTest
@testable import NotesExport

/// Words one every 0.4 s, sentence by sentence, starting at `start`.
private func speech(_ sentences: [String], from start: Double, every: Double = 0.4) -> [TranscriptWord] {
    var time = start
    return sentences.flatMap { sentence -> [TranscriptWord] in
        let words = sentence.split(separator: " ").map { word -> TranscriptWord in
            defer { time += every }
            return TranscriptWord(text: String(word), start: time, end: time + every * 0.8)
        }
        time += 1
        return words
    }
}

private let sorting = [
    "Aaj hum bubble sort seekhenge array ke saath.",
    "Bubble sort mein adjacent elements ko swap karte hain.",
    "Har pass ke baad largest element array ke end mein jaata hai.",
    "Yaad rakhna bubble sort ki time complexity n square hoti hai.",
]
private let trees = [
    "Ab binary tree ki baat karte hain jisme har node ke do child hote hain.",
    "Tree ka root node sabse upar hota hai aur leaf node neeche.",
    "Binary search tree mein left child root se chhota hota hai.",
    "Tree traversal inorder preorder aur postorder hota hai.",
]

final class SectionSplitterTests: XCTestCase {
    func testAShortClassIsOneSection() {
        let words = speech(sorting, from: 0)
        let sections = SectionSplitter.split(words: words, duration: 30, snapshotTimes: [10])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].words.count, words.count)
        XCTAssertEqual(sections[0].snapshots, [0])
    }

    func testCutsWhereTheTopicChanges() {
        let first = speech(Array(repeating: sorting, count: 5).flatMap { $0 }, from: 0, every: 1.7)
        let change = first.last!.end + 2
        let second = speech(Array(repeating: trees, count: 5).flatMap { $0 }, from: change, every: 1.5)
        let duration = second.last!.end + 1
        let sections = SectionSplitter.split(words: first + second, duration: duration, snapshotTimes: [change - 3, duration - 1])
        XCTAssertEqual(sections.count, 2)
        XCTAssertEqual(sections[1].start, change, accuracy: 0.01)
        XCTAssertEqual(sections.map(\.snapshots), [[0], [1]])
        XCTAssertEqual(sections[0].words.count + sections[1].words.count, first.count + second.count)
    }

    func testSilenceStillGivesOneSection() {
        let sections = SectionSplitter.split(words: [], duration: 1200, snapshotTimes: [5, 900])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].snapshots, [0, 1])
    }
}

final class BasicNotesTests: XCTestCase {
    func testWritesAHeadingAndPointsFromWhatWasSaid() async throws {
        let sections = [
            SectionText(start: 0, end: 60, words: speech(sorting, from: 0)),
            SectionText(start: 60, end: 120, words: speech(trees, from: 60)),
        ]
        let written = try await BasicNotesProvider().write(sections, title: "DSA", script: .hinglish)
        XCTAssertEqual(written.count, 2)
        XCTAssertTrue(written[0].heading.lowercased().contains("sort"), written[0].heading)
        XCTAssertTrue(written[1].heading.lowercased().contains("tree"), written[1].heading)
        XCTAssertTrue((3...6).contains(written[0].keyPoints.count), "\(written[0].keyPoints)")
        XCTAssertTrue(written[0].keyPoints.allSatisfy { $0.first?.isUppercase == true && !$0.hasSuffix(".") })
    }

    func testLeavesOutFillerWords() async throws {
        var words = speech(["Toh matlab array ka first element sabse chhota hota hai."], from: 0)
        words[0].isFiller = true
        words[1].isFiller = true
        let written = try await BasicNotesProvider().write([SectionText(start: 0, end: 10, words: words)], title: "", script: .hinglish)
        XCTAssertEqual(written[0].keyPoints, ["Array ka first element sabse chhota hota hai"])
    }

    func testNothingSaidGivesNoPoints() async throws {
        let written = try await BasicNotesProvider().write([SectionText(start: 0, end: 10, words: [])], title: "", script: .hinglish)
        XCTAssertEqual(written, [WrittenSection(heading: "Part 1", keyPoints: [])])
    }
}

final class NotesMakerTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private var meta: LectureMeta {
        LectureMeta(title: "Sorting basics", recordedAt: Date(timeIntervalSince1970: 1_800_000_000), duration: 30, state: .recorded,
                    script: .hinglish, source: "Test")
    }

    func testMakesNotesAndAPDFFromAFolder() async throws {
        try await writeBoardMovie(to: folder.appending(path: "original.mov"), seconds: 30,
                                  changes: [(2, [(60, 60, 300, 30)], false), (16, [(60, 200, 200, 30)], true)])
        let transcript = Transcript(model: "test", words: [.hinglish: speech(sorting, from: 1)])
        let maker = NotesMaker(server: { nobody }) // nothing listens there
        let notes = try await maker.makeNotes(folder: folder, meta: meta, transcript: transcript, basicOnly: false) { _ in }

        XCTAssertEqual(notes.mode, .basic, "falls back when the server can't be reached")
        XCTAssertEqual(notes.aiSkipped, "The Boardlight server can't be reached.")
        XCTAssertFalse(notes.noWritingDetected)
        XCTAssertEqual(notes.sections.count, 1)
        XCTAssertEqual(notes.sections[0].snapshots, ["snapshots/001.jpg", "snapshots/002.jpg"])
        for file in notes.sections[0].snapshots {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: file).path), file)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "snapshots.partial").path))
        XCTAssertEqual(NotesDocument.read(from: folder), notes)

        let pdf = try XCTUnwrap(PDFDocument(url: folder.appending(path: "notes.pdf")))
        XCTAssertEqual(pdf.pageCount, notes.pageCount)
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 2)
        XCTAssertEqual(pdf.page(at: 0)?.bounds(for: .mediaBox).size, NotesPDF.page)
        let text = pdf.string ?? ""
        XCTAssertTrue(text.contains("Sorting basics"), text)
        XCTAssertTrue(text.contains("Watch this part"), text)
        XCTAssertTrue(text.contains("Boardlight"), text)
    }

    private func notes(with maker: NotesMaker) async throws -> NotesDocument {
        try await writeBoardMovie(to: folder.appending(path: "original.mov"), seconds: 30,
                                  changes: [(2, [(60, 60, 300, 30)], false)])
        let transcript = Transcript(model: "test", words: [.hinglish: speech(sorting, from: 1)])
        return try await maker.makeNotes(folder: folder, meta: meta, transcript: transcript, basicOnly: false) { _ in }
    }

    func testClaudesNotesAreNotReplacedWhenTheServerFails() async throws {
        let earlier = NotesDocument(mode: .ai, script: .hinglish, sections: [
            NotesSection(heading: "Written by Claude", keyPoints: ["kept"], start: 0, end: 30, topic: .empty),
        ], pageCount: 2)
        try earlier.write(to: folder)
        do {
            _ = try await notes(with: NotesMaker(server: { nobody }))
            XCTFail("expected the server's failure")
        } catch is URLError {}
        XCTAssertEqual(NotesDocument.read(from: folder), earlier)
        // Asking for basic notes on purpose still works.
        let basic = try await NotesMaker(server: { nobody }).makeNotes(
            folder: folder, meta: meta, transcript: Transcript(model: "test", words: [.hinglish: speech(sorting, from: 1)]),
            basicOnly: true) { _ in }
        XCTAssertEqual(basic.mode, .basic)
        XCTAssertNil(basic.aiSkipped)
    }

    func testATitleOnTheBoardBecomesTheHeading() async throws {
        let made = try await notes(with: NotesMaker(readTitle: { _ in "Bubble Sort" }))
        XCTAssertEqual(made.sections.map(\.heading), ["Bubble Sort"])
    }

    func testATextReaderThatStallsDoesNotHoldUpTheNotes() async throws {
        let stalled = NotesMaker(readTitle: { _ in Thread.sleep(forTimeInterval: 60); return "Too late" }, titleTimeLimit: 0.5)
        let started = Date()
        let made = try await notes(with: stalled)
        XCTAssertLessThan(Date().timeIntervalSince(started), 30)
        XCTAssertNotEqual(made.sections.first?.heading, "Too late")
        XCTAssertFalse(made.sections.first?.heading.isEmpty ?? true)
    }

    func testLongNotesFlowOntoMorePages() throws {
        let long = Array(repeating: "A key point long enough to need a second line when it is drawn on an A4 page, with more words.", count: 40)
        let notes = NotesDocument(mode: .basic, script: .hinglish,
                                  sections: [NotesSection(heading: "Long", keyPoints: long, start: 0, end: 30, topic: .empty)])
        XCTAssertGreaterThanOrEqual(try NotesMaker().writePDF(notes, folder: folder, meta: meta), 3)
    }

    func testASilentStillRecordingHasNoNotes() async throws {
        try await writeBoardMovie(to: folder.appending(path: "original.mov"), seconds: 10, changes: [])
        do {
            _ = try await NotesMaker().makeNotes(folder: folder, meta: meta, transcript: Transcript(model: "test", words: [.hinglish: []]), basicOnly: false) { _ in }
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is NotesError, "\(error)")
        }
        XCTAssertNil(NotesDocument.read(from: folder))
    }
}

private let nobody = ServerAccess(url: URL(string: "http://127.0.0.1:1")!, session: "none")

/// Against a running server and a signed-in session
/// (`BOARDLIGHT_NOTES_SERVER=http://127.0.0.1:8787 BOARDLIGHT_SESSION=…`).
final class LiveServerNotesTests: XCTestCase {
    func testTheAppAndServerAgreeOnTheFormat() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["BOARDLIGHT_NOTES_SERVER"].flatMap(URL.init(string:)),
              let session = environment["BOARDLIGHT_SESSION"] else {
            throw XCTSkip("set BOARDLIGHT_NOTES_SERVER and BOARDLIGHT_SESSION")
        }
        let sections = [
            SectionText(start: 0, end: 60, words: speech(sorting, from: 0)),
            SectionText(start: 60, end: 120, words: speech(trees, from: 60)),
        ]
        let written = try await ServerNotesProvider(access: ServerAccess(url: url, session: session), lecture: UUID()).write(sections, title: "DSA", script: .hinglish)
        XCTAssertEqual(written.count, 2)
        XCTAssertFalse(written[0].heading.isEmpty)
        print("LIVE server:", written)
    }
}

/// Makes notes for a class folder that already has a transcript (`BOARDLIGHT_LIVE_CLASS=<folder>`).
final class LiveClassNotesTests: XCTestCase {
    func testMakeNotesForAClassFolder() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_CLASS"] else { throw XCTSkip("set BOARDLIGHT_LIVE_CLASS") }
        let folder = URL(fileURLWithPath: path)
        let meta = try XCTUnwrap(LectureFolders.meta(in: folder))
        let transcript = try XCTUnwrap(Transcript.read(from: folder))
        let started = Date()
        let notes = try await NotesMaker().makeNotes(folder: folder, meta: meta, transcript: transcript, basicOnly: false) { _ in }
        print("LIVE notes: \(Date().timeIntervalSince(started)) s", notes.sections, notes.pageCount, notes.noWritingDetected)
    }
}

final class BoardTitleTests: XCTestCase {
    private func line(_ text: String, height: Double = 0.04, top: Double, confidence: Float = 1) -> BoardTitle.Line {
        BoardTitle.Line(text: text, height: height, top: top, confidence: confidence)
    }

    func testTakesTheBigLineAtTheTop() {
        let lines = [line("File Edit View", height: 0.015, top: 0.005), line("5 1 4 2 8", top: 0.25),
                     line("Bubble Sort:", height: 0.07, top: 0.08), line("compare neighbours", top: 0.4)]
        XCTAssertEqual(BoardTitle.choose(lines), "Bubble Sort")
    }

    func testRefusesWhatIsNotATitle() {
        XCTAssertNil(BoardTitle.choose([]))
        XCTAssertNil(BoardTitle.choose([line("x = 4 + 2", height: 0.06, top: 0.1)]), "mostly numbers")
        XCTAssertNil(BoardTitle.choose([line("first step", top: 0.1), line("second step", top: 0.2), line("third step", top: 0.3)]),
                     "all the same size")
        XCTAssertNil(BoardTitle.choose([line("Blurry words", height: 0.06, top: 0.1, confidence: 0.3)]))
        XCTAssertNil(BoardTitle.choose([line("A very long sentence written large across the whole board", height: 0.06, top: 0.1)]))
    }
}

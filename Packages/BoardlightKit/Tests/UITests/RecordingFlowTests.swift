import Capture
import Library
import XCTest
@testable import UI

/// Stands in for ScreenCaptureKit: writes a placeholder movie where the real recorder would.
@MainActor
private final class FakeEngine: RecordingEngine {
    var onUnexpectedStop: ((String) -> Void)?
    var elapsed: TimeInterval = 42
    var level = 0.5
    var isPenActive = false
    var startError: Error?
    private(set) var request: RecordingRequest?
    private(set) var paused = false

    func start(_ request: RecordingRequest) async throws {
        if let startError { throw startError }
        self.request = request
        try Data("movie".utf8).write(to: request.movieURL)
    }
    func pause() { paused = true }
    func resume() { paused = false }
    func stop() async throws -> RecordingResult {
        RecordingResult(duration: elapsed, loggedInput: true, pointerHidden: request?.hidesPointer ?? false)
    }
}

private struct FakeTranscriber: TranscriptionService {
    var downloaded = true
    var fails = false
    let translationModel = "translator"

    func isDownloaded(model: String) -> Bool { downloaded }
    func transcribe(movie: URL, model: String, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> Transcript {
        if fails { throw CocoaError(.fileReadUnknown) }
        progress(.transcribing(0.5))
        let words = [TranscriptWord(text: "namaste", start: 0, end: 1)]
        return Transcript(model: model, words: [.hinglish: words, .hindi: words])
    }
    func translate(movie: URL, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> [TranscriptWord] {
        [TranscriptWord(text: "hello", start: 0, end: 1)]
    }
}

/// Writes notes.json without looking at any video.
private struct FakeNotes: NotesService {
    var fails = false
    var aiSkipped: String?
    var asked = Asked()

    final class Asked: @unchecked Sendable { var basicOnly: [Bool] = [] }

    func makeNotes(folder: URL, meta: LectureMeta, transcript: Transcript, basicOnly: Bool,
                   progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> NotesDocument {
        if fails { throw CocoaError(.fileReadUnknown) }
        asked.basicOnly.append(basicOnly)
        progress(.writingNotes)
        var notes = NotesDocument(mode: .basic, script: meta.script, sections: [
            NotesSection(heading: "Namaste", keyPoints: ["Hello"], start: 0, end: meta.duration, topic: .empty),
        ], pageCount: 2)
        notes.aiSkipped = basicOnly ? nil : aiSkipped
        try notes.write(to: folder)
        return notes
    }
    func writePDF(_ notes: NotesDocument, folder: URL, meta: LectureMeta) throws -> Int {
        try Data(meta.title.utf8).write(to: folder.appending(path: NotesDocument.pdfName))
        return 3
    }
}

/// Writes reels.json without looking at any video.
private struct FakeReels: ReelService {
    func pickReels(folder: URL, meta: LectureMeta, transcript: Transcript,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> ReelsDocument {
        var document = ReelsDocument.read(from: folder) ?? ReelsDocument(clips: [])
        progress(0.5)
        document.clips.append(ReelClip(title: "Reel \(document.clips.count + 1)", start: 0, end: 30, duration: 28))
        try document.write(to: folder)
        return document
    }
}

@MainActor
final class RecordingFlowTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var engine: FakeEngine!
    private var granted: Set<CapturePermission> = []
    private let suite = "boardlight.tests"

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "bl-ui-\(UUID())", directoryHint: .isDirectory)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(root.path, forKey: "outputFolder")
        defaults.set(false, forKey: "countdown")
        engine = FakeEngine()
        granted = [.screenRecording, .microphone, .inputMonitoring]
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func makeModel(transcriber: FakeTranscriber? = nil, notes: FakeNotes? = nil, reels: FakeReels? = nil) -> AppModel {
        let environment = CaptureEnvironment(
            permission: { [unowned self] in granted.contains($0) ? .granted : .notGranted },
            request: { _ in false },
            sources: { [CaptureSourceInfo(id: "display:1", name: "Test display", detail: "", isWindow: false)] },
            microphones: { [MicrophoneInfo(id: "mic", name: "Test mic")] },
            defaultMicrophoneID: { "mic" })
        return AppModel(onboardingComplete: true, engine: engine, transcriber: transcriber, notes: notes, reels: reels, environment: environment, defaults: defaults)
    }

    private func wait(until condition: @autoclosure () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    private var classFolders: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    }

    func testStartPauseStopSavesAClassAndOpensIt() async throws {
        let model = makeModel()
        XCTAssertTrue(model.visibleLectures.isEmpty, "a live library starts from the folder, not sample data")
        model.lectureTitle = "Recursion"
        model.startRecording()
        try await wait(until: model.phase == .recording)
        XCTAssertEqual(engine.request?.sourceID, "display:1")
        XCTAssertEqual(engine.request?.microphoneID, "mic")
        XCTAssertTrue(model.visibleLectures.isEmpty, "the class being recorded isn't listed yet")

        model.togglePause()
        XCTAssertTrue(engine.paused)
        model.togglePause()
        XCTAssertFalse(engine.paused)

        model.stopRecording()
        try await wait(until: model.phase == .idle)
        let lecture = try XCTUnwrap(model.visibleLectures.first)
        XCTAssertEqual(lecture.title, "Recursion")
        XCTAssertEqual(lecture.status, .recorded)
        XCTAssertEqual(lecture.duration, 42)
        XCTAssertTrue(lecture.inputLogged)
        XCTAssertEqual(model.openLectureID, lecture.id)
        XCTAssertEqual(model.lectureTitle, "")
    }

    func testAFailedStartLeavesNoFolderAndSaysWhy() async throws {
        engine.startError = RecordingError.sourceMissing
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .idle && model.lastRecordingFailed)
        XCTAssertEqual(model.failureTitle, "Recording didn't start")
        XCTAssertEqual(model.failureMessage, RecordingError.sourceMissing.errorDescription)
        XCTAssertEqual(classFolders, [])
    }

    func testNoScreenPermissionMeansNoRecording() async throws {
        granted = [.microphone]
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .idle && model.toast != nil)
        XCTAssertNil(engine.request)
        XCTAssertEqual(classFolders, [])
    }

    func testNoMicrophonePermissionMeansNoRecording() async throws {
        granted = [.screenRecording]
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .idle && model.lastRecordingFailed)
        XCTAssertNil(engine.request)
    }

    func testAnUnexpectedStopKeepsWhatWasRecorded() async throws {
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .recording)
        engine.onUnexpectedStop?("The window closed.")
        try await wait(until: model.phase == .idle)
        XCTAssertTrue(model.lastRecordingFailed)
        XCTAssertNil(model.openLectureID, "stays on the library, where the message is")
        XCTAssertEqual(model.visibleLectures.count, 1)
    }

    func testQuittingWhileRecordingSavesFirst() async throws {
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .recording)
        XCTAssertTrue(model.hasUnsavedRecording)
        await model.saveBeforeQuitting()
        XCTAssertFalse(model.hasUnsavedRecording)
        XCTAssertEqual(model.visibleLectures.count, 1)
    }

    func testCancellingTheCountdownRecordsNothing() async throws {
        defaults.set(true, forKey: "countdown")
        let model = makeModel()
        model.startRecording()
        try await wait(until: model.phase == .countdown(3))
        model.cancelCountdown()
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(model.phase, .idle)
        XCTAssertNil(engine.request)
    }

    func testAClassIsTranscribedAfterRecordingAndTranslatedOnRequest() async throws {
        let transcriber = FakeTranscriber()
        let model = makeModel(transcriber: transcriber)
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.visibleLectures.first?.isTranscribed == true)
        let lecture = try XCTUnwrap(model.visibleLectures.first)
        XCTAssertTrue(model.jobs.isEmpty)
        XCTAssertNotNil(lecture.transcripts[.hinglish])
        XCTAssertNil(lecture.transcripts[.english])

        model.requestEnglish(lecture.id)
        try await wait(until: model.visibleLectures.first?.transcripts[.english] != nil)
        XCTAssertNotNil(model.visibleLectures.first?.transcripts[.hinglish], "translating keeps the other scripts")

        let url = try XCTUnwrap(model.exportSubtitles(try XCTUnwrap(model.visibleLectures.first)))
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("namaste"))
    }

    func testNothingIsDownloadedWithoutAsking() async throws {
        let transcriber = FakeTranscriber(downloaded: false)
        let model = makeModel(transcriber: transcriber)
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle)
        XCTAssertTrue(model.jobs.isEmpty)
        XCTAssertEqual(model.visibleLectures.first?.isTranscribed, false)
    }

    func testAFailedTranscriptionSaysWhyAndCanBeRetried() async throws {
        let transcriber = FakeTranscriber(downloaded: false, fails: true)
        let model = makeModel(transcriber: transcriber)
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle)
        let id = try XCTUnwrap(model.visibleLectures.first?.id)
        model.requestTranscript(id)
        try await wait(until: model.jobs[id]?.isActive == false)
        model.cancelTranscription(id)
        XCTAssertNil(model.jobs[id])
    }

    func testChoicesSurviveARestart() {
        let first = makeModel()
        first.defaultScript = .hindi
        first.selectedMicID = "mic"
        first.recordShortcut = RecordShortcut(keyCode: 96, modifiers: [.control], keyLabel: "F5")
        let second = makeModel()
        XCTAssertEqual(second.defaultScript, .hindi)
        XCTAssertEqual(second.selectedMicID, "mic")
        XCTAssertEqual(second.recordShortcut.display, "⌃F5")
    }

    // MARK: Notes

    private func record(_ model: AppModel) async throws -> UUID {
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle && !model.visibleLectures.isEmpty)
        return model.visibleLectures[0].id
    }

    func testNotesFollowTheTranscriptByThemselves() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes())
        var ready: [String] = []
        model.notesReady = { ready.append($0) }
        let id = try await record(model)
        try await wait(until: model.store.lecture(id)?.sections.isEmpty == false && model.jobs[id] == nil)
        XCTAssertEqual(model.store.lecture(id)?.sections.first?.heading, "Namaste")
        XCTAssertEqual(model.store.lecture(id)?.notesPageCount, 2)
        XCTAssertEqual(model.store.lecturesWithNotes.map(\.id), [id])
        XCTAssertEqual(ready.count, 1)
    }

    func testEditedNotesAreSavedAndRedrawn() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes())
        let id = try await record(model)
        try await wait(until: model.store.lecture(id)?.sections.isEmpty == false && model.jobs[id] == nil)

        model.store.update(id) { $0.sections[0].heading = "My heading" }
        let folder = try XCTUnwrap(model.store.lecture(id)?.folder)
        XCTAssertEqual(NotesDocument.read(from: folder)?.sections.first?.heading, "My heading")
        XCTAssertTrue(model.redrawNotesPDF(id))
        XCTAssertEqual(model.store.lecture(id)?.notesPageCount, 3)

        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(id)?.sections.first?.heading, "My heading")
        XCTAssertEqual(model.store.lecture(id)?.notesPageCount, 3)
    }

    func testReelsFollowTheNotesAndChoicesSurviveAReload() async throws {
        engine.elapsed = 120
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        let id = try await record(model)
        try await wait(until: model.store.lecture(id)?.reels.count == 1 && model.jobs[id] == nil)
        let reel = try XCTUnwrap(model.store.lecture(id)?.reels.first)
        XCTAssertEqual(reel.end, 30)
        XCTAssertEqual(reel.captions[.hinglish], "namaste")

        model.store.setDecision(.kept, reel: reel.id, in: id)
        model.store.update(id) { $0.reels[0].title = "Base case" }
        model.requestReels(id)
        try await wait(until: model.store.lecture(id)?.reels.count == 2 && model.jobs[id] == nil)
        let again = try XCTUnwrap(model.store.lecture(id)?.reels.first)
        XCTAssertEqual(again.title, "Base case")
        XCTAssertEqual(again.decision, .kept)
    }

    func testAClassUnderAMinuteGetsNoReels() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        let id = try await record(model)
        try await wait(until: model.store.lecture(id)?.sections.isEmpty == false && model.jobs[id] == nil)
        XCTAssertEqual(model.store.lecture(id)?.reels.count, 0)
    }

    func testThePointerIsLeftOutOnlyWhenItCanBeDrawnBack() async throws {
        let model = makeModel()
        _ = try await record(model)
        XCTAssertEqual(engine.request?.hidesPointer, true)
        let folder = root.appending(path: try XCTUnwrap(classFolders.first))
        XCTAssertEqual(LectureFolders.meta(in: folder)?.pointerHidden, true)

        granted.remove(.inputMonitoring)
        let second = makeModel()
        second.startRecording()
        try await wait(until: second.phase == .recording)
        XCTAssertEqual(engine.request?.hidesPointer, false)
        second.stopRecording()
        try await wait(until: second.phase == .idle)
    }

    /// Exports everything from a real class folder (`BOARDLIGHT_LIVE_CLASS=<folder>`).
    func testExportAllFromARealClass() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDLIGHT_LIVE_CLASS"] else { throw XCTSkip("set BOARDLIGHT_LIVE_CLASS") }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: root.appending(path: "class"))
        let model = makeModel()
        model.revealFiles = nil
        let lecture = try XCTUnwrap(model.visibleLectures.first)
        let out = root.appending(path: "out")
        model.exportAll(lecture, into: out)
        for _ in 0..<3000 where model.export != nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(model.export)
        let target = out.appending(path: AppModel.fileName(lecture.title))
        let files = try FileManager.default.contentsOfDirectory(atPath: target.path).sorted()
        print("LIVE export:", files)
        XCTAssertTrue(files.contains("Full class.mp4") && files.contains("Full class.srt") && files.contains("Notes.pdf"), "\(files)")
        XCTAssertGreaterThanOrEqual(files.filter { $0.hasPrefix("0") }.count, 3, "\(files)")
    }

    func testTheReasonClaudeWasNotUsedIsSaid() async throws {
        let notes = FakeNotes(aiSkipped: "AI notes are paused until tomorrow.")
        let model = makeModel(transcriber: FakeTranscriber(), notes: notes)
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.toast?.text.contains("paused until tomorrow") == true)
    }

    func testAskingForBasicNotesKeepsThatRunOnTheMac() async throws {
        let notes = FakeNotes()
        let model = makeModel(transcriber: FakeTranscriber(), notes: notes)
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: notes.asked.basicOnly == [false])
        let id = try XCTUnwrap(model.store.lectures.first?.id)
        try await wait(until: model.jobs[id] == nil)
        model.requestNotes(id, basicOnly: true)
        try await wait(until: notes.asked.basicOnly == [false, true])
    }

    func testNotesThatFailSayWhyAndCanBeRetried() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(fails: true))
        let id = try await record(model)
        try await wait(until: model.jobs[id]?.isActive == false)
        XCTAssertEqual(model.jobs[id]?.kind, .notes)
        XCTAssertEqual(model.store.lecture(id)?.isTranscribed, true, "the transcript is kept")
        XCTAssertEqual(model.store.lecture(id)?.sections, [])
    }

    // MARK: Deleting

    /// A trash inside the test folder's neighbour, so nothing lands in the real one.
    private var trash: URL { root.appendingPathExtension("trash") }

    private func useTestTrash(_ model: AppModel) {
        let trash = trash
        model.moveToTrash = { item in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: item, to: trash.appending(path: "\(UUID())-\(item.lastPathComponent)"))
        }
    }

    private var trashed: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []).map { String($0.dropFirst(37)) }.sorted()
    }

    /// Records a class and waits for its transcript, notes and first reel.
    private func classWithNotesAndReel(_ model: AppModel) async throws -> Lecture {
        engine.elapsed = 90 // under a minute gets no reels
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle && model.visibleLectures.first?.reels.count == 1)
        return try XCTUnwrap(model.visibleLectures.first)
    }

    func testDeletingAClassMovesItsFolderToTheTrash() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        useTestTrash(model)
        defer { try? FileManager.default.removeItem(at: trash) }
        let lecture = try await classWithNotesAndReel(model)
        model.openLectureID = lecture.id

        await model.delete(.lecture(lecture.id))
        XCTAssertNil(model.openLectureID)
        XCTAssertTrue(model.visibleLectures.isEmpty)
        XCTAssertEqual(classFolders, [])
        XCTAssertEqual(trashed, [lecture.folder!.lastPathComponent], "recoverable, not destroyed")
        model.reloadLibrary()
        XCTAssertTrue(model.visibleLectures.isEmpty)
    }

    func testDeletingAClassStopsItsWorkFirst() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        useTestTrash(model)
        defer { try? FileManager.default.removeItem(at: trash) }
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle)
        let lecture = try XCTUnwrap(model.visibleLectures.first)
        XCTAssertNotNil(model.jobs[lecture.id], "the transcript starts by itself")

        await model.delete(.lecture(lecture.id))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(classFolders, [], "no late write brings the folder back")
        XCTAssertNil(model.jobs[lecture.id])
        XCTAssertTrue(model.visibleLectures.isEmpty)
    }

    func testATrashThatRefusesKeepsTheClass() async throws {
        let model = makeModel()
        model.moveToTrash = { _ in throw CocoaError(.fileWriteNoPermission) }
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle)
        let lecture = try XCTUnwrap(model.visibleLectures.first)
        await model.delete(.lecture(lecture.id))
        XCTAssertEqual(model.visibleLectures.map(\.id), [lecture.id])
        XCTAssertEqual(classFolders.count, 1)
    }

    func testDeletingNotesKeepsTheRecordingAndReels() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        useTestTrash(model)
        defer { try? FileManager.default.removeItem(at: trash) }
        let lecture = try await classWithNotesAndReel(model)
        XCTAssertTrue(model.redrawNotesPDF(lecture.id))

        await model.delete(.notes(lecture.id))
        let after = try XCTUnwrap(model.store.lecture(lecture.id))
        XCTAssertTrue(after.sections.isEmpty)
        XCTAssertEqual(after.reels.count, 1)
        XCTAssertTrue(after.isTranscribed)
        XCTAssertEqual(trashed, ["notes.json", "notes.pdf"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: after.movieURL!.path))
    }

    func testDeletingSectionsAndKeyPointsIsSaved() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        useTestTrash(model)
        defer { try? FileManager.default.removeItem(at: trash) }
        let lecture = try await classWithNotesAndReel(model)
        let first = lecture.sections[0]
        model.store.update(lecture.id) {
            $0.sections.append(NotesSection(heading: "Second", keyPoints: ["a", "b"], start: 1, end: 2, topic: .empty))
        }
        let second = try XCTUnwrap(model.store.lecture(lecture.id)?.sections.last)

        model.deleteKeyPoint(0, section: second.id, in: lecture.id)
        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(lecture.id)?.sections.map(\.keyPoints), [["Hello"], ["b"]])

        await model.delete(.section(first.id, lecture: lecture.id))
        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(lecture.id)?.sections.map(\.heading), ["Second"])

        await model.delete(.section(try XCTUnwrap(model.store.lecture(lecture.id)?.sections.first?.id), lecture: lecture.id))
        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(lecture.id)?.sections, [], "the last section takes the notes with it")
    }

    func testDeletingAReelIsSaved() async throws {
        let model = makeModel(transcriber: FakeTranscriber(), notes: FakeNotes(), reels: FakeReels())
        useTestTrash(model)
        defer { try? FileManager.default.removeItem(at: trash) }
        let lecture = try await classWithNotesAndReel(model)
        model.requestReels(lecture.id)
        try await wait(until: model.store.lecture(lecture.id)?.reels.count == 2 && model.jobs[lecture.id] == nil)
        let reels = try XCTUnwrap(model.store.lecture(lecture.id)?.reels)

        await model.delete(.reel(reels[0].id, lecture: lecture.id))
        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(lecture.id)?.reels.map(\.id), [reels[1].id])

        await model.delete(.reel(reels[1].id, lecture: lecture.id))
        model.reloadLibrary()
        XCTAssertEqual(model.store.lecture(lecture.id)?.reels, [])
    }

    func testClassesRecordedBySomeoneSignedInCarryTheirName() async throws {
        let model = makeModel()
        model.store.account = Account(email: "asha@school.in", plan: .free, creditsLeft: 3, creditsTotal: 3, renewalDate: nil)
        model.store.account.name = "Asha"
        model.startRecording()
        try await wait(until: model.phase == .recording)
        model.stopRecording()
        try await wait(until: model.phase == .idle)
        model.reloadLibrary()
        XCTAssertEqual(model.visibleLectures.first?.creator, Creator(name: "Asha", email: "asha@school.in"))
    }
}

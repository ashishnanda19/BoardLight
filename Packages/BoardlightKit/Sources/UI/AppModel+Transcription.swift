import Foundation
import Library

/// Work on one class's transcript, notes or reels.
public struct TranscriptionJob: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case transcript, english, notes, reels }
    public enum State: Equatable, Sendable {
        case waiting
        case running(TranscriptionStage)
        case failed(String)
    }
    public var kind: Kind
    public var state: State

    public var isActive: Bool {
        if case .failed = state { return false }
        return true
    }
}

/// One job at a time, and none started while a class is being recorded.
extension AppModel {
    public func requestTranscript(_ id: UUID) { enqueue(.transcript, for: id) }
    public func requestEnglish(_ id: UUID) { enqueue(.english, for: id) }

    /// Makes (or remakes) the notes, making the transcript first if there isn't one.
    public func requestNotes(_ id: UUID, basicOnly: Bool = false) {
        guard let lecture = store.lecture(id), notesService != nil else { return }
        if basicOnly { basicOnlyJobs.insert(id) } else { basicOnlyJobs.remove(id) }
        enqueue(lecture.isTranscribed ? .notes : .transcript, for: id)
    }

    /// Notes the user asked for. Without credits for a class Claude hasn't written yet, offer
    /// the choices instead of starting (SPEC 3.8).
    public func askForNotes(_ id: UUID) {
        let writtenByClaude = store.lecture(id)?.folder.flatMap(NotesDocument.read(from:))?.mode == .ai
        if hasSession, store.account.isOut, !basicNotesOnly, !writtenByClaude {
            upgradeLecture = id
            showUpgradeSheet = true
        } else {
            requestNotes(id)
        }
    }

    /// Picks reels, or more of them.
    public func requestReels(_ id: UUID) {
        guard let lecture = store.lecture(id), reelService != nil else { return }
        enqueue(lecture.isTranscribed ? .reels : .transcript, for: id)
    }

    private func enqueue(_ kind: TranscriptionJob.Kind, for id: UUID) {
        let engine: Any? = switch kind {
        case .notes: notesService
        case .reels: reelService
        case .transcript, .english: transcriber
        }
        guard engine != nil, jobs[id]?.isActive != true else { return }
        jobs[id] = TranscriptionJob(kind: kind, state: .waiting)
        jobQueue.append(id)
        startNextJob()
    }

    public func cancelTranscription(_ id: UUID) {
        jobQueue.removeAll { $0 == id }
        jobs[id] = nil
        if runningJob?.id == id { runningJob?.task.cancel() }
    }

    func startNextJob() {
        guard runningJob == nil, phase == .idle, !jobQueue.isEmpty else { return }
        let id = jobQueue.removeFirst()
        guard let job = jobs[id], let lecture = store.lecture(id), let folder = lecture.folder, let movie = lecture.movieURL else {
            jobs[id] = nil
            startNextJob()
            return
        }
        let model = whisperModel.repositoryName
        let firstStage: TranscriptionStage = switch job.kind {
        case .notes: .findingBoard(0)
        case .reels: .cuttingReels(0)
        case .transcript, .english: .loadingModel
        }
        jobs[id]?.state = .running(firstStage)
        let task = Task { @MainActor in
            let progress: @Sendable (TranscriptionStage) -> Void = { [weak self] stage in
                Task { @MainActor in self?.note(stage, for: id) }
            }
            do {
                try await run(job.kind, folder: folder, movie: movie, model: model, progress: progress)
                // Cancelled too late to stop the work: nothing may follow from it.
                try Task.checkCancellation()
                jobs[id] = nil
                reloadLibrary()
                if job.kind == .notes, let reason = store.lecture(id)?.folder.flatMap(NotesDocument.read(from:))?.aiSkipped {
                    show("AI notes weren't used: \(reason) Basic notes are ready.", kind: .info)
                }
                let title = store.lecture(id)?.title ?? lecture.title
                switch job.kind {
                case .notes:
                    notesReady?(title)
                    // Reels follow the first notes (SPEC 3.5), unless the class is too short.
                    if let done = store.lecture(id), done.reels.isEmpty, !done.isVeryShort,
                       done.transcripts.values.contains(where: { !$0.isEmpty }) {
                        requestReels(id)
                    }
                case .reels:
                    reelsReady?(title)
                case .transcript, .english:
                    transcriptReady?(title)
                    // Notes follow a first transcript by themselves (SPEC 4.3).
                    if job.kind == .transcript, store.lecture(id)?.sections.isEmpty == true { requestNotes(id) }
                }
            } catch {
                // A cancelled job has already been removed.
                if !Task.isCancelled { jobs[id] = TranscriptionJob(kind: job.kind, state: .failed(error.localizedDescription)) }
            }
            // Credits may have been used.
            if job.kind == .notes || job.kind == .reels { Task { await refreshAccount() } }
            runningJob = nil
            startNextJob()
        }
        runningJob = (id, task)
    }

    private func run(_ kind: TranscriptionJob.Kind, folder: URL, movie: URL, model: String,
                     progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws {
        if kind == .notes {
            guard let notesService, let meta = LectureFolders.meta(in: folder), let transcript = Transcript.read(from: folder) else {
                throw CocoaError(.fileNoSuchFile)
            }
            let id = meta.id
            _ = try await notesService.makeNotes(folder: folder, meta: meta, transcript: transcript,
                                                 basicOnly: basicOnlyJobs.remove(id) != nil, progress: progress)
            return
        }
        if kind == .reels {
            guard let reelService, let meta = LectureFolders.meta(in: folder), let transcript = Transcript.read(from: folder) else {
                throw CocoaError(.fileNoSuchFile)
            }
            _ = try await reelService.pickReels(folder: folder, meta: meta, transcript: transcript) { progress(.cuttingReels($0)) }
            return
        }
        guard let transcriber else { return }
        var transcript: Transcript
        if kind == .english {
            guard let existing = Transcript.read(from: folder) else { throw CocoaError(.fileNoSuchFile) }
            transcript = existing
            transcript.setWords(try await transcriber.translate(movie: movie, progress: progress), for: .english)
        } else {
            transcript = try await transcriber.transcribe(movie: movie, model: model, progress: progress)
        }
        try Task.checkCancellation()
        try transcript.write(to: folder)
    }

    // MARK: Notes

    /// Redraws notes.pdf after the notes or the title were edited. Returns false if it couldn't.
    @discardableResult
    public func redrawNotesPDF(_ id: UUID) -> Bool {
        guard jobs[id]?.isActive != true || jobs[id]?.kind == .reels, let notesService, let folder = store.lecture(id)?.folder,
              let meta = LectureFolders.meta(in: folder), var notes = NotesDocument.read(from: folder) else { return false }
        do {
            let pages = try notesService.writePDF(notes, folder: folder, meta: meta)
            if pages != notes.pageCount {
                notes.pageCount = pages
                try notes.write(to: folder)
                store.update(id) { $0.notesPageCount = pages }
            }
            return true
        } catch {
            show("notes.pdf couldn't be saved.", kind: .error)
            return false
        }
    }

    private func note(_ stage: TranscriptionStage, for id: UUID) {
        if case .running = jobs[id]?.state { jobs[id]?.state = .running(stage) }
    }

    /// Writes captions.srt into the class folder in the chosen script.
    public func exportSubtitles(_ lecture: Lecture) -> URL? {
        guard let folder = lecture.folder, let transcript = Transcript.read(from: folder) else { return nil }
        let text = transcript.srt(lecture.script)
        let url = folder.appending(path: "captions.srt")
        do {
            guard !text.isEmpty else { throw CocoaError(.fileWriteUnknown) }
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            show("The captions couldn't be saved.", kind: .error)
            return nil
        }
        show("Saved captions.srt (\(lecture.script.spokenName)) in the class folder.")
        return url
    }
}

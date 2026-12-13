import Foundation
import Library

/// Work on one class's transcript.
public struct TranscriptionJob: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case transcript, english }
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

/// One transcription at a time, and none started while a class is being recorded.
extension AppModel {
    public func requestTranscript(_ id: UUID) { enqueue(.transcript, for: id) }
    public func requestEnglish(_ id: UUID) { enqueue(.english, for: id) }

    private func enqueue(_ kind: TranscriptionJob.Kind, for id: UUID) {
        guard transcriber != nil, jobs[id]?.isActive != true else { return }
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
        guard runningJob == nil, phase == .idle, let transcriber, !jobQueue.isEmpty else { return }
        let id = jobQueue.removeFirst()
        guard let job = jobs[id], let lecture = store.lecture(id), let folder = lecture.folder, let movie = lecture.movieURL else {
            jobs[id] = nil
            startNextJob()
            return
        }
        let model = whisperModel.repositoryName
        jobs[id]?.state = .running(.loadingModel)
        let task = Task { @MainActor in
            let progress: @Sendable (TranscriptionStage) -> Void = { [weak self] stage in
                Task { @MainActor in self?.note(stage, for: id) }
            }
            do {
                var transcript: Transcript
                switch job.kind {
                case .transcript:
                    transcript = try await transcriber.transcribe(movie: movie, model: model, progress: progress)
                case .english:
                    guard let existing = Transcript.read(from: folder) else { throw CocoaError(.fileNoSuchFile) }
                    transcript = existing
                    transcript.setWords(try await transcriber.translate(movie: movie, progress: progress), for: .english)
                }
                try Task.checkCancellation()
                try transcript.write(to: folder)
                jobs[id] = nil
                reloadLibrary()
                transcriptReady?(store.lecture(id)?.title ?? lecture.title)
            } catch {
                // A cancelled job has already been removed.
                if !Task.isCancelled { jobs[id] = TranscriptionJob(kind: job.kind, state: .failed(error.localizedDescription)) }
            }
            runningJob = nil
            startNextJob()
        }
        runningJob = (id, task)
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

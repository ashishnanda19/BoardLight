import AppKit
import Library
import ReelRenderer

/// A video being saved. One at a time.
public struct ExportJob: Equatable, Sendable {
    public var lectureID: UUID
    public var label: String
    public var progress: Double
}

extension AppModel {
    func material(_ lecture: Lecture) -> ClassMaterial? {
        guard let folder = lecture.folder, let meta = LectureFolders.meta(in: folder) else { return nil }
        return ClassMaterial(folder: folder, meta: meta)
    }

    func fullOptions(_ lecture: Lecture) -> ClassMaterial.FullOptions {
        .init(cutFillers: cutFillers, speed: speedUpFactor, burnInCaptions: burnInCaptions,
              captionScale: captionSize, script: lecture.script)
    }

    func reelPlan(_ reel: Reel, in lecture: Lecture, material: ClassMaterial) -> RenderPlan? {
        guard let end = reel.end, end > reel.start else { return nil }
        return material.reel(reel.start...end, title: reel.title, script: lecture.script, captionScale: captionSize,
                             smallAndMarked: store.account.hasWatermark)
    }

    public func cancelExport() {
        exportTask?.cancel()
    }

    /// Something that quitting now would leave half done.
    public var hasUnfinishedWork: Bool { hasUnsavedRecording || export != nil }

    /// Saves a recording in progress and clears away an unfinished export.
    public func finishBeforeQuitting() async {
        if hasUnsavedRecording { await saveBeforeQuitting() }
        cancelExport()
        await exportTask?.value
    }

    /// Saves the kept reels into the class's reels folder.
    public func exportKeptReels(_ lecture: Lecture) {
        guard let folder = lecture.folder else { return }
        let steps = reelSteps(lecture.keptReels, in: lecture, into: folder.appending(path: ReelsDocument.folderName))
        start(steps, for: lecture.id, done: steps.count == 1 ? "Saved 1 reel." : "Saved \(steps.count) reels.")
    }

    /// Saves the edited class to `url`, with matching subtitles beside it.
    public func exportVideo(_ lecture: Lecture, to url: URL) {
        guard let step = videoStep(lecture, to: url) else { return }
        start([step], for: lecture.id, done: "Saved the video and its subtitles.")
    }

    /// Notes, kept reels (all reels not discarded if none are kept) and the edited video.
    public func exportAll(_ lecture: Lecture, into directory: URL) {
        guard let folder = lecture.folder else { return }
        let target = directory.appending(path: Self.fileName(lecture.title), directoryHint: .isDirectory)
        var steps: [ExportStep] = []
        let notes = folder.appending(path: NotesDocument.pdfName)
        if FileManager.default.fileExists(atPath: notes.path) {
            steps.append(ExportStep(label: "Copying notes", url: target.appending(path: "Notes.pdf")) { url, _ in
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.copyItem(at: notes, to: url)
            })
        }
        let reels = lecture.keptReels.isEmpty ? lecture.reels.filter { $0.decision != .discarded } : lecture.keptReels
        steps += reelSteps(reels, in: lecture, into: target)
        if let video = videoStep(lecture, to: target.appending(path: "Full class.mp4")) { steps.append(video) }
        start(steps, for: lecture.id, done: "Saved everything from this class.")
    }

    // MARK: Steps

    struct ExportStep {
        var label: String
        var url: URL
        var run: @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> Void
    }

    static func fileName(_ title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return cleaned.isEmpty ? "Class" : String(cleaned.prefix(80))
    }

    private func reelSteps(_ reels: [Reel], in lecture: Lecture, into directory: URL) -> [ExportStep] {
        guard let material = material(lecture) else { return [] }
        let movie = material.movie
        return reels.enumerated().compactMap { number, reel in
            guard let plan = reelPlan(reel, in: lecture, material: material) else { return nil }
            let name = String(format: "%02d ", number + 1) + Self.fileName(reel.title) + ".mp4"
            return ExportStep(label: "Saving reel \(number + 1) of \(reels.count)", url: directory.appending(path: name)) { url, progress in
                try await VideoRenderer.export(movie: movie, plan: plan, to: url, progress: progress)
            }
        }
    }

    private func videoStep(_ lecture: Lecture, to url: URL) -> ExportStep? {
        guard let material = material(lecture) else { return nil }
        let options = fullOptions(lecture)
        let plan = material.full(options)
        let subtitles = material.subtitles(options.script, for: plan.timeline)
        let movie = material.movie
        return ExportStep(label: "Saving the class video", url: url) { url, progress in
            try await VideoRenderer.export(movie: movie, plan: plan, to: url, progress: progress)
            if !subtitles.isEmpty {
                try subtitles.write(to: url.deletingPathExtension().appendingPathExtension("srt"), atomically: true, encoding: .utf8)
            }
        }
    }

    private func start(_ steps: [ExportStep], for id: UUID, done: String) {
        guard export == nil else {
            show("Wait for the current export to finish.", kind: .info)
            return
        }
        guard !steps.isEmpty else {
            show("There's nothing to export from this class yet.", kind: .info)
            return
        }
        export = ExportJob(lectureID: id, label: steps[0].label, progress: 0)
        exportTask = Task { @MainActor in
            do {
                for (number, step) in steps.enumerated() {
                    export?.label = step.label
                    try FileManager.default.createDirectory(at: step.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let count = Double(steps.count)
                    try await step.run(step.url) { [weak self] part in
                        Task { @MainActor in
                            if self?.export != nil { self?.export?.progress = (Double(number) + part) / count }
                        }
                    }
                    try Task.checkCancellation()
                }
                show(done)
                revealFiles?(steps.map(\.url))
            } catch {
                if !Task.isCancelled { show(error.localizedDescription, kind: .error) }
            }
            export = nil
            exportTask = nil
        }
    }
}

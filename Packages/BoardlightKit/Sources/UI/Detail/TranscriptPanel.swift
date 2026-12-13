import DesignSystem
import Library
import SwiftUI

/// The transcript of a recorded class, or the way to make one.
struct TranscriptPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lecture: Lecture
    @ObservedObject var playback: Playback

    private var job: TranscriptionJob? {
        model.jobs[lecture.id].flatMap { $0.kind == .notes ? nil : $0 }
    }
    private var paragraphs: [TranscriptParagraph]? { lecture.transcripts[lecture.script] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Transcript").textStyle(.h3).foregroundStyle(Palette.ink)
                ScriptToggle(selection: Binding(
                    get: { lecture.script },
                    set: { value in store.update(lecture.id) { $0.script = value } }
                ), compact: true)
            }
            .padding(Space.lg)
            Rectangle().fill(Palette.line).frame(height: 1)
            content
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        if let paragraphs, !paragraphs.isEmpty {
            words(paragraphs)
            footer
        } else if let job, job.isActive {
            progress(job)
        } else if case .failed(let message) = job?.state {
            note(title: "That didn't finish", text: message, action: "Try again") { retry() }
        } else if lecture.isTranscribed && paragraphs != nil {
            note(title: "No speech found", text: "Boardlight didn't hear anyone speaking in this class. Check which microphone was chosen.", action: nil) {}
        } else if lecture.isTranscribed && lecture.script == .english {
            note(title: "No English yet",
                     text: "English captions are a translation, made on this Mac. Word timings are approximate." + downloadNote(for: model.transcriber?.translationModel),
                     action: "Translate to English") { model.requestEnglish(lecture.id) }
        } else {
            note(title: "No transcript yet",
                     text: "Made on this Mac. Your audio never leaves it." + downloadNote(for: model.whisperModel.repositoryName),
                     action: "Make transcript") { model.requestTranscript(lecture.id) }
        }
    }

    private func retry() {
        if job?.kind == .english { model.cancelTranscription(lecture.id); model.requestEnglish(lecture.id) }
        else { model.cancelTranscription(lecture.id); model.requestTranscript(lecture.id) }
    }

    private func downloadNote(for name: String?) -> String {
        guard let name, let transcriber = model.transcriber, !transcriber.isDownloaded(model: name) else { return "" }
        let size = name == WhisperModel.largeV3.repositoryName ? "610 MB" : "480 MB"
        return " The speech model is downloaded once (\(size))."
    }

    private func note(title: String, text: String, action: String?, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
            Text(text).textStyle(.small).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                PrimaryButton(action, size: .small, action: perform)
            }
        }
        .padding(Space.lg)
    }

    private func progress(_ job: TranscriptionJob) -> some View {
        let (text, value): (String, Double?) = switch job.state {
        case .running(.downloading(let part)): ("Downloading the speech model", part)
        case .running(.loadingModel): ("Preparing the speech model. The first time can take a couple of minutes.", nil)
        case .running(.transcribing(let part)): (job.kind == .english ? "Translating your class" : "Listening to your class", part)
        default: (model.phase == .idle ? "Waiting for another class to finish" : "Waiting until you stop recording", nil)
        }
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(value.map { "\(text): \(Int($0 * 100))%" } ?? text)
                .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let value {
                ThinProgressBar(value: value, height: 6)
            }
            SecondaryButton("Cancel", size: .small) { model.cancelTranscription(lecture.id) }
        }
        .padding(Space.lg)
    }

    private func words(_ paragraphs: [TranscriptParagraph]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.lg) {
                ForEach(paragraphs) { paragraph in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Button { playback.seek(to: paragraph.start) } label: {
                            Text(Format.duration(paragraph.start)).textStyle(.captionSemibold).foregroundStyle(Palette.muted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Jump to \(Format.duration(paragraph.start))")
                        FlowLayout(spacing: 4, lineSpacing: 6, alignment: .leading) {
                            ForEach(paragraph.tokens) { token in
                                TranscriptTokenView(token: token, script: lecture.script, isCurrent: isCurrent(token), dimmed: false) {
                                    playback.seek(to: token.start)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Space.lg)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Rectangle().fill(Palette.line).frame(height: 1)
            VStack(alignment: .leading, spacing: Space.sm) {
                if lecture.fillerSavings >= 1 {
                    Text("Filler words and long pauses add up to \(Format.savings(lecture.fillerSavings)). Cutting them from the video isn't available yet.")
                        .textStyle(.small).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SecondaryButton("Export .srt", systemImage: "captions.bubble", size: .small) {
                    if let url = model.exportSubtitles(lecture) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.lg)
        }
    }

    private func isCurrent(_ token: TranscriptToken) -> Bool {
        if case .word(_, _, let start, let end, _) = token { return playback.time >= start && playback.time < end }
        return false
    }
}

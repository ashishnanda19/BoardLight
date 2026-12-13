import AVKit
import DesignSystem
import Library
import ReelRenderer
import SwiftUI

/// A recorded class: its notes, its reels, or the video with its transcript.
struct RecordedLectureView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID
    @StateObject private var playback = Playback()
    @State private var title = ""
    @FocusState private var editingTitle: Bool
    /// Before (the recording) or after (the automatic edit).
    @State private var edited = false
    @State private var saved: TimeInterval = 0

    var body: some View {
        if let lecture = store.lecture(lectureID) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    BackButton(title: model.sidebar == .notes ? "Notes" : (model.sidebar == .reels ? "Reels" : "Library")) {
                        model.openLectureID = nil
                    }
                    HStack(spacing: Space.md) {
                        TextField("Class title", text: $title)
                            .textFieldStyle(.plain)
                            .textStyle(.h2)
                            .foregroundStyle(Palette.ink)
                            .focused($editingTitle)
                            .onSubmit { rename(lecture) }
                            .accessibilityLabel("Class title")
                        SecondaryButton("Delete class", systemImage: "trash", size: .small, tone: .danger) {
                            model.pendingDelete = .lecture(lecture.id)
                        }
                        PrimaryButton("Export all", systemImage: "square.and.arrow.up", size: .small) { exportAll(lecture) }
                            .disabled(model.export != nil)
                    }
                    HStack(spacing: Space.sm) {
                        Text(details(lecture)).textStyle(.body).foregroundStyle(Palette.muted)
                        if lecture.creator == nil, model.usesRealAccount, store.account.isSignedIn {
                            Button("Add my name") { model.claim(lecture.id) }.buttonStyle(.inlineLink)
                        }
                    }
                    if let export = model.export, export.lectureID == lecture.id {
                        HStack(spacing: Space.sm) {
                            Text("\(export.label): \(Int(export.progress * 100))%").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                            ThinProgressBar(value: export.progress, height: 6).frame(maxWidth: 260)
                            Button("Cancel") { model.cancelExport() }.buttonStyle(.inlineLink)
                        }
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.lg)
                UnderlineTabs(selection: $model.detailTab, items: [
                    (DetailTab.notes, "Notes", !lecture.sections.isEmpty && lecture.notesMode == .basic ? "Basic" : nil),
                    (DetailTab.reels, "Reels", lecture.reels.isEmpty ? nil : "\(lecture.reels.count)"),
                    (DetailTab.video, "Full video", nil),
                ])
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.md)
                Rectangle().fill(Palette.line).frame(height: 1)
                if model.detailTab == .notes {
                    RecordedNotesTab(store: store, lecture: lecture) { time in
                        model.detailTab = .video
                        playback.seek(to: time)
                    }
                } else if model.detailTab == .reels {
                    RecordedReelsTab(store: store, lecture: lecture)
                } else {
                    HStack(spacing: 0) {
                        video(lecture)
                        Rectangle().fill(Palette.line).frame(width: 1)
                        TranscriptPanel(store: store, lecture: lecture, playback: playback)
                            .frame(width: 340)
                    }
                }
            }
            .onAppear {
                title = lecture.title
                if let movie = lecture.movieURL { playback.showOriginal(movie) }
                // A class without notes opens on its video.
                if lecture.sections.isEmpty && model.detailTab == .notes && model.jobs[lecture.id]?.kind != .notes {
                    model.detailTab = .video
                }
            }
            .onDisappear { playback.stop() }
            .onChange(of: model.detailTab) { _, tab in
                if tab != .video { playback.player.pause() }
            }
            .onChange(of: editingTitle) { _, editing in
                if !editing { rename(lecture) }
            }
        }
    }

    private func video(_ lecture: Lecture) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack(spacing: Space.sm) {
                    SegmentedPills(selection: $edited, options: [.init(false, title: "Before"), .init(true, title: "After")])
                    Spacer()
                    if let folder = lecture.folder {
                        SecondaryButton("Show in Finder", size: .small) {
                            NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: LectureFolders.movieName)])
                        }
                    }
                    PrimaryButton("Export video", systemImage: "square.and.arrow.up", size: .small) { exportVideo(lecture) }
                        .disabled(model.export != nil)
                }
                MoviePlayer(player: playback.player)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                VStack(alignment: .leading, spacing: Space.md) {
                    setting($model.cutFillers, "Cut fillers and long pauses",
                            (saved >= 1 ? "The edit is \(Format.savings(saved)) shorter. " : "") + "Silences while you draw are kept. The original is too.")
                    setting($model.burnInCaptions, "Burn in captions", "In \(lecture.script.spokenName). A matching .srt is saved with the video either way.")
                    HStack(spacing: Space.md) {
                        Text("Silent writing speed").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                        SegmentedPills(selection: $model.speedUpFactor, options: [.init(1.5, title: "1.5x"), .init(2.0, title: "2x")])
                    }
                }
                fact(lecture.inputLogged ? "checkmark.circle" : "pencil.slash",
                     lecture.inputLogged
                        ? "Pen and pointer movements were saved, so the edit zooms in where you write."
                        : "Pen movements weren't saved, so the edit can't zoom in. Check that Input Monitoring is allowed before your next class.")
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .task(id: EditKey(edited: edited, cutFillers: model.cutFillers, speed: model.speedUpFactor, captions: model.burnInCaptions,
                          size: model.captionSize, script: lecture.script, transcribed: lecture.isTranscribed)) {
            apply(lecture)
        }
    }

    private struct EditKey: Equatable {
        var edited, cutFillers: Bool
        var speed: Double
        var captions: Bool
        var size: Double
        var script: CaptionScript
        var transcribed: Bool
    }

    /// Puts the chosen version in the player.
    private func apply(_ lecture: Lecture) {
        guard let movie = lecture.movieURL, let material = model.material(lecture) else { return }
        saved = max(0, lecture.duration - material.fullTimeline(cutFillers: model.cutFillers, speed: model.speedUpFactor).duration)
        if edited {
            playback.show(movie, plan: material.full(model.fullOptions(lecture)), autoplay: false)
        } else {
            playback.showOriginal(movie)
        }
    }

    private func setting(_ value: Binding<Bool>, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            InkSwitch(isOn: value, label: title)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func exportVideo(_ lecture: Lecture) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = AppModel.fileName(lecture.title) + ".mp4"
        if panel.runModal() == .OK, let url = panel.url { model.exportVideo(lecture, to: url) }
    }

    private func exportAll(_ lecture: Lecture) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export here"
        panel.message = "Boardlight saves the notes, reels and edited video in a new folder here."
        if panel.runModal() == .OK, let url = panel.url { model.exportAll(lecture, into: url) }
    }

    private func details(_ lecture: Lecture) -> String {
        [Format.recordedDate(lecture.recordedAt), Format.duration(lecture.duration), lecture.sourceName,
         lecture.creator.map { "By \($0.displayName)" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func fact(_ image: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: image).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
            Text(text).textStyle(.small).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rename(_ lecture: Lecture) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            title = lecture.title
        } else if name != lecture.title {
            store.update(lecture.id) { $0.title = name }
        }
    }
}

/// The player and where it is, so the transcript can follow and seek. Times are the
/// recording's, whether the original or the edit is playing.
@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    @Published var time: TimeInterval = 0
    /// Where the player is in what it is playing.
    @Published var editTime: TimeInterval = 0
    private var observer: Any?
    private var timeline: EditTimeline?
    /// The recording that is playing unedited, so it isn't loaded again over itself.
    private var original: URL?
    /// Goes up with every change of video, so a slow one can't replace a newer one.
    private var generation = 0

    private func watch() {
        observer = observer ?? player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.editTime = time.seconds
                self.time = self.timeline?.sourceTime(at: time.seconds) ?? time.seconds
            }
        }
    }

    /// The recording as it is, at the same moment as before.
    func showOriginal(_ url: URL) {
        generation += 1
        guard original != url else { return }
        original = url
        let moment = time
        timeline = nil
        watch()
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        if moment > 0 { jump(to: moment) }
    }

    /// An edit or a reel of the recording.
    func show(_ movie: URL, plan: RenderPlan, autoplay: Bool) {
        generation += 1
        let wanted = generation, moment = time
        let resume = autoplay || player.rate != 0
        original = nil
        player.pause()
        watch()
        Task { @MainActor in
            guard let item = try? await VideoRenderer.playerItem(movie: movie, plan: plan), wanted == generation else { return }
            timeline = plan.timeline
            player.replaceCurrentItem(with: item)
            if autoplay {
                await player.seek(to: .zero)
            } else {
                jump(to: moment)
            }
            if resume { player.play() }
        }
    }

    private func jump(to source: TimeInterval) {
        let target = timeline?.outputTime(of: source) ?? source
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seek(to seconds: TimeInterval) {
        time = seconds
        jump(to: seconds)
        player.play()
    }

    func stop() {
        generation += 1
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        timeline = nil
        original = nil
        time = 0
        editTime = 0
        player.replaceCurrentItem(with: nil)
    }
}

/// AppKit's player, with or without its usual controls.
struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer
    var controls = true

    /// Without controls, clicks go to whatever holds the player.
    private final class View: AVPlayerView {
        var takesClicks = true
        override func hitTest(_ point: NSPoint) -> NSView? { takesClicks ? super.hitTest(point) : nil }
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = View()
        view.takesClicks = controls
        view.controlsStyle = controls ? .inline : .none
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}
